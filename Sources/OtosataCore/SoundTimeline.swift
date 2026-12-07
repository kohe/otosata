import Foundation

/// Feature values only. No audio buffers, files, or network data are retained.
public struct SoundColor: Equatable {
    public var hue: Double
    public var intensity: Double

    public init(hue: Double = 0.58, intensity: Double = 0) {
        self.hue = hue
        self.intensity = intensity
    }
}

/// Time-based smoothing and a fixed-size 60-second ring (10 samples/second).
/// Accepts background-relative activity for brightness; frequency controls hue.
public struct SoundTimeline {
    public static let capacity = 600
    public static let interval = 0.1
    public private(set) var current = SoundColor()
    public private(set) var revision = 0
    private var values = [SoundColor?](repeating: nil, count: capacity)
    private var next = 0
    private var lastTime: Double?
    private var lastBucket: Int?

    public init(hue: Double = 0.58) { current = SoundColor(hue: hue) }

    public var history: [SoundColor?] {
        Array(values[next...] + values[..<next])
    }

    @discardableResult
    public mutating func consume(dbfs: Double, centroidHz: Double?, now: Double, activity: Double? = nil) -> SoundColor {
        guard now.isFinite, now >= 0, now < Double(Int.max) / 10 - 1 else { return current }
        if let lastTime, now < lastTime { return current }
        let elapsed = lastTime.map { now - $0 }
        let previous = current
        let dt = min(1, max(0, elapsed ?? 0))
        let rawIntensity = dbfs.isFinite ? min(1, max(0, (dbfs + 75) / 65)) : 0
        let targetIntensity = activity.map { $0.isFinite ? min(1, max(0, $0)) : 0 } ?? rawIntensity
        // Blue -> cyan -> green -> amber -> red, continuous on a log-frequency scale.
        var targetHue = current.hue
        if let hz = centroidHz, hz.isFinite, hz > 0, targetIntensity > 0 {
            let frequency = min(1, max(0, log2(hz / 150) / log2(6000 / 150)))
            targetHue = 0.65 - 0.65 * frequency
        }
        current.intensity += (targetIntensity - current.intensity) * (1 - exp(-dt / 0.65))
        current.hue += (targetHue - current.hue) * (1 - exp(-dt / 0.9))
        if targetIntensity == 0, current.intensity < 0.002 { current.intensity = 0 }
        lastTime = now
        let bucket = Int(floor(now / Self.interval + 1e-6))
        if let lastBucket, bucket == lastBucket {
            values[(next + Self.capacity - 1) % Self.capacity] = current
            return current
        }
        if let lastBucket {
            let missing = min(Self.capacity, max(0, bucket - lastBucket - 1))
            for index in 0..<missing {
                // Small scheduling delays are not microphone discontinuities.
                // Interpolate the displayed colors, never the captured audio.
                if let elapsed, elapsed <= 3 * Self.interval + 1e-6 {
                    let fraction = Double(index + 1) / Double(missing + 1)
                    append(SoundColor(hue: previous.hue + (current.hue - previous.hue) * fraction,
                                      intensity: previous.intensity + (current.intensity - previous.intensity) * fraction))
                } else {
                    append(nil)
                }
            }
        }
        append(current)
        lastBucket = bucket
        return current
    }

    /// Reset smoothing on resume/device changes while retaining the past colors.
    public mutating func breakContinuity() {
        current = SoundColor(hue: current.hue)
        lastTime = nil
    }

    public mutating func clear() { self = SoundTimeline() }

    private mutating func append(_ sample: SoundColor?) {
        revision &+= 1
        values[next] = sample
        next = (next + 1) % Self.capacity
    }
}
