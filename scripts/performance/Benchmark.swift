import AppKit
import AVFoundation
import Darwin
import OtosataCore
import QuartzCore

// This file is compiled with copies of the production renderer and audio mailbox.
// It captures no microphone audio, changes no preferences, and exits after a run.
enum BenchmarkProbe {
    static var measuring = false
    static var verify = false
    static var colorConversions = 0
    static var renderMilliseconds: [Double] = []
    static var fingerprints: [String] = []

    static func recordRender(since start: UInt64) {
        if measuring {
            renderMilliseconds.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
    }

    static func observe(_ colors: [CGColor]) {
        guard verify else { return }
        // FNV-1a over actual gradient components, including alpha/color-space shape.
        var hash: UInt64 = 14695981039346656037
        for color in colors {
            for value in [Double(color.numberOfComponents)] + (color.components ?? []).map(Double.init) {
                var bits = value.bitPattern.littleEndian
                withUnsafeBytes(of: &bits) { bytes in
                    for byte in bytes { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
                }
            }
        }
        fingerprints.append(String(hash, radix: 16))
    }
}

private struct ProcessSample: Codable {
    var wall: Double
    var cpuSeconds: Double
    var residentBytes: UInt64?
    var footprintBytes: UInt64?

    static func take() -> ProcessSample {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        var vm = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return ProcessSample(wall: ProcessInfo.processInfo.systemUptime, cpuSeconds: cpu,
                             residentBytes: result == KERN_SUCCESS ? vm.resident_size : nil,
                             footprintBytes: result == KERN_SUCCESS ? vm.phys_footprint : nil)
    }
}

@MainActor
private final class Runner {
    let mode: String
    let seconds: Double
    let output: URL
    let overlay = MenuBarOverlay()
    var timeline = SoundTimeline()
    var mailbox: AudioMailbox?
    var producer: DispatchSourceTimer?
    var timer: Timer?
    var launched = ProcessInfo.processInfo.systemUptime
    var start: ProcessSample?
    var samples: [ProcessSample] = []
    var nextSample = 0.0
    var audioBuffers = 0
    let warmup = 3.0

    init(mode: String, seconds: Double, output: URL) {
        self.mode = mode
        self.seconds = seconds
        self.output = output
    }

    func begin() {
        if mode == "verify" {
            verifyOutput()
            return
        }
        if mode != "paused" {
            for tick in 0..<600 {
                let t = Double(tick) / 10
                timeline.consume(dbfs: -45 + 25 * sin(t * 0.7),
                                 centroidHz: 150 * pow(40, (sin(t * 0.4) + 1) / 2), now: t)
            }
            startSyntheticInput()
        }
        launched = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func startSyntheticInput() {
        let mailbox = AudioMailbox(settings: MonitorSettings())
        self.mailbox = mailbox
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        // Precompute all input samples, so signal generation is outside measurement.
        let buffers = (0..<64).map { index -> AVAudioPCMBuffer in
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
            buffer.frameLength = 1024
            let amplitude = Float(0.03 + 0.25 * (sin(Double(index) * 0.3) + 1) / 2)
            let bin = 4 + index * 2
            for frame in 0..<1024 {
                let value = amplitude * Float(sin(2 * .pi * Double(bin * frame) / 1024))
                buffer.floatChannelData![0][frame] = value
                buffer.floatChannelData![1][frame] = -value
            }
            return buffer
        }
        let queue = DispatchQueue(label: "Otosata.Performance.SyntheticAudio", qos: .userInitiated)
        let producer = DispatchSource.makeTimerSource(queue: queue)
        var index = 0
        var sampleTime: AVAudioFramePosition = 0
        producer.schedule(deadline: .now(), repeating: 1024.0 / 48000, leeway: .microseconds(100))
        producer.setEventHandler {
            mailbox.consume(buffers[index % buffers.count], at: AVAudioTime(sampleTime: sampleTime, atRate: 48000))
            sampleTime += 1024
            index += 1
        }
        self.producer = producer
        producer.resume()
    }

    func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        if start == nil, now - launched >= warmup {
            start = ProcessSample.take()
            BenchmarkProbe.colorConversions = 0
            BenchmarkProbe.renderMilliseconds.removeAll(keepingCapacity: true)
            BenchmarkProbe.measuring = true
            nextSample = now
        }
        if let start, now >= nextSample {
            samples.append(ProcessSample.take())
            nextSample = now + 1
            if now - start.wall >= seconds {
                finish()
                return
            }
        }
        if let mailbox {
            let snapshot = mailbox.snapshot()
            timeline.consume(dbfs: snapshot.visualDBFS, centroidHz: snapshot.visualCentroidHz,
                             now: 60 + now - launched)
            overlay.show(current: timeline.current, history: timeline.history,
                         revision: timeline.revision, theme: mode == "grayscale" ? .grayscale : .color)
            CATransaction.flush()
        }
    }

    func verifyOutput() {
        BenchmarkProbe.verify = true
        var now = 1.0
        for tick in 0..<900 {
            now += tick.isMultiple(of: 2) ? 0.095 : 0.105
            if tick == 220 { timeline.breakContinuity(); now += 1.5 }
            if tick == 460 { timeline.clear() }
            if tick == 700 { now += 80 }
            timeline.consume(dbfs: -45 + 25 * sin(Double(tick) * 0.07),
                             centroidHz: 150 * pow(40, (sin(Double(tick) * 0.04) + 1) / 2), now: now)
            overlay.show(current: timeline.current, history: timeline.history,
                         revision: timeline.revision, theme: (tick / 150).isMultiple(of: 2) ? .color : .grayscale)
        }
        write(["mode": "verify", "frames": BenchmarkProbe.fingerprints.count,
               "fingerprints": BenchmarkProbe.fingerprints])
    }

    func finish() {
        BenchmarkProbe.measuring = false
        let end = ProcessSample.take()
        let duration = end.wall - start!.wall
        let renders = BenchmarkProbe.renderMilliseconds.sorted()
        func percentile(_ p: Double) -> Double {
            renders.isEmpty ? 0 : renders[min(renders.count - 1, Int(Double(renders.count - 1) * p))]
        }
        write([
            "scope": "production audio processing, timeline and AppKit renderer; synthetic input; excludes AVAudioEngine capture and SwiftUI controls",
            "mode": mode, "warmupSeconds": warmup, "elapsedSeconds": duration,
            "cpuPercentOneCore": 100 * (end.cpuSeconds - start!.cpuSeconds) / duration,
            "residentMeanBytes": samples.compactMap(\.residentBytes).map { Double($0) }.reduce(0,+) / Double(max(1,samples.count)),
            "footprintMeanBytes": samples.compactMap(\.footprintBytes).map { Double($0) }.reduce(0,+) / Double(max(1,samples.count)),
            "residentEndBytes": end.residentBytes as Any,
            "renderCount": renders.count, "renderMedianMs": percentile(0.5),
            "renderP95Ms": percentile(0.95),
            "colorConversions": BenchmarkProbe.colorConversions,
            "colorConversionsPerRender": renders.isEmpty ? 0 : Double(BenchmarkProbe.colorConversions) / Double(renders.count),
            "screens": NSScreen.screens.map { ["widthPoints": $0.frame.width, "heightPoints": $0.frame.height,
                                               "scale": $0.backingScaleFactor] }
        ])
    }

    func write(_ result: [String: Any]) {
        producer?.cancel()
        timer?.invalidate()
        overlay.hide()
        do {
            let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: output, options: .atomic)
            print(String(decoding: data, as: UTF8.self))
            exit(0)
        } catch {
            fputs("Benchmark output failed: \(error)\n", stderr)
            exit(1)
        }
    }
}

@main
@MainActor
struct BenchmarkMain {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 4, ["color", "grayscale", "paused", "verify"].contains(args[1]),
              let seconds = Double(args[2]), seconds > 0 else {
            fputs("Usage: OtosataBenchmark color|grayscale|paused|verify seconds output.json\n", stderr)
            exit(2)
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        guard !NSScreen.screens.isEmpty else {
            fputs("No GUI screens are available. Run in a logged-in macOS GUI session.\n", stderr)
            exit(3)
        }
        let runner = Runner(mode: args[1], seconds: seconds, output: URL(fileURLWithPath: args[3]))
        runner.begin()
        withExtendedLifetime(runner) { NSApplication.shared.run() }
    }
}
