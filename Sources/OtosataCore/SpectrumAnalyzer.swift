import Accelerate
import Foundation

/// A coarse spectral centroid, not pitch detection or sound classification.
/// The tap owns this instance. FFT storage/setup are allocated before capture.
public final class SpectrumAnalyzer {
    private let count = 1024
    private let setup: vDSP_DFT_Setup?
    private let ring: UnsafeMutablePointer<Float>
    private let window: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imaginary: UnsafeMutablePointer<Float>
    private let outputReal: UnsafeMutablePointer<Float>
    private let outputImaginary: UnsafeMutablePointer<Float>
    private var cursor = 0
    private var filled = 0
    private var lastAnalysis = -Double.infinity
    public private(set) var centroidHz: Double?
    public private(set) var bands = SoundBands()

    public init() {
        setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(count), .FORWARD)
        ring = .allocate(capacity: count)
        window = .allocate(capacity: count)
        real = .allocate(capacity: count)
        imaginary = .allocate(capacity: count)
        outputReal = .allocate(capacity: count)
        outputImaginary = .allocate(capacity: count)
        ring.initialize(repeating: 0, count: count)
        imaginary.initialize(repeating: 0, count: count)
        for i in 0..<count {
            window[i] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(count - 1)))
        }
    }

    /// Reads the most energetic channel so opposite-phase stereo does not cancel.
    /// Keeps only 1024 temporary samples; calculates a spectrum at most 10 Hz.
    public func consume(channelData: UnsafePointer<UnsafeMutablePointer<Float>>, channelCount: Int,
                        frameCount: Int, stride: Int, sampleRate: Double, dbfs: Double, now: Double) {
        guard channelCount > 0, frameCount > 0, stride > 0,
              sampleRate.isFinite, sampleRate > 0, now.isFinite else { return }
        guard dbfs.isFinite, dbfs > -85 else {
            centroidHz = nil
            bands = SoundBands()
            filled = 0
            return
        }
        var selected = 0
        var maximum: Float = -1
        for channel in 0..<channelCount {
            var energy: Float = 0
            vDSP_measqv(channelData[channel], vDSP_Stride(stride), &energy, vDSP_Length(frameCount))
            if energy.isFinite, energy > maximum { maximum = energy; selected = channel }
        }
        // Only the most recent window is needed if the hardware delivers a large buffer.
        for frame in max(0, frameCount - count)..<frameCount {
            let sample = channelData[selected][frame * stride]
            ring[cursor] = sample.isFinite ? sample : 0
            cursor = (cursor + 1) % count
            filled = min(count, filled + 1)
        }
        guard filled == count, now - lastAnalysis >= 0.1, let setup else { return }
        lastAnalysis = now
        for i in 0..<count { real[i] = ring[(cursor + i) % count] * window[i] }
        vDSP_DFT_Execute(setup, real, imaginary, outputReal, outputImaginary)
        var weighted = 0.0
        var total = 0.0
        var low = 0.0, mid = 0.0, high = 0.0
        for bin in 1..<(count / 2) {
            let frequency = Double(bin) * sampleRate / Double(count)
            guard frequency >= 80, frequency <= 12000 else { continue }
            let r = Double(outputReal[bin])
            let i = Double(outputImaginary[bin])
            let magnitude = sqrt(r * r + i * i)
            weighted += frequency * magnitude
            total += magnitude
            let power = r * r + i * i
            if frequency < 500 { low += power }
            else if frequency < 2000 { mid += power }
            else { high += power }
        }
        centroidHz = total > 1e-8 ? weighted / total : nil
        let power = low + mid + high
        bands = power > 1e-16 ? SoundBands(low: sqrt(low / power), mid: sqrt(mid / power), high: sqrt(high / power)) : SoundBands()
    }

    deinit {
        if let setup { vDSP_DFT_DestroySetup(setup) }
        ring.deallocate()
        window.deallocate()
        real.deallocate()
        imaginary.deallocate()
        outputReal.deallocate()
        outputImaginary.deallocate()
    }
}
