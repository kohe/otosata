import Foundation
import Accelerate

/// Digital full scale, not a measurement of sound pressure (dB SPL).
public enum VolumeLevel {
    public static let floorDBFS = -120.0

    public static func dbfs(rms: Double) -> Double {
        guard rms.isFinite, rms > 0 else { return floorDBFS }
        return min(0, max(floorDBFS, 20 * log10(rms)))
    }

    /// Reads planar or interleaved Float32 audio in place, without copying samples.
    public static func rms(channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
                           channelCount: Int, frameCount: Int, stride: Int) -> Double {
        guard channelCount > 0, frameCount > 0, stride > 0 else { return 0 }
        var sumSquares = 0.0
        for channel in 0..<channelCount {
            var meanSquare: Float = 0
            vDSP_measqv(channelData[channel], vDSP_Stride(stride), &meanSquare, vDSP_Length(frameCount))
            sumSquares += meanSquare.isFinite ? Double(meanSquare) : 0
        }
        return sqrt(sumSquares / Double(channelCount))
    }

    /// All channels contribute equal weight; opposite phases do not cancel.
    public static func rms<S: Sequence>(samples: S) -> Double where S.Element == Float {
        var energy = 0.0
        var count = 0
        for sample in samples {
            let value = sample.isFinite ? Double(sample) : 0
            energy += value * value
            count += 1
        }
        return count > 0 ? sqrt(energy / Double(count)) : 0
    }
}

public struct MonitorSettings: Equatable {
    public var thresholdDBFS: Double
    public var requiredDuration: Double

    public init(thresholdDBFS: Double = -30, requiredDuration: Double = 0.5) {
        self.thresholdDBFS = thresholdDBFS.isFinite ? min(0, max(-85, thresholdDBFS)) : -30
        self.requiredDuration = requiredDuration.isFinite ? min(3, max(0.2, requiredDuration)) : 0.5
    }
}

/// Uses captured audio duration, not UI timer ticks. A below-threshold buffer
/// resets the continuous interval. Call reset on pause, device or setting changes.
public struct ThresholdDetector {
    public private(set) var elapsed = 0.0
    public private(set) var isWarning = false

    public init() {}

    @discardableResult
    public mutating func consume(dbfs: Double, duration: Double, settings: MonitorSettings) -> Bool {
        guard dbfs.isFinite, duration.isFinite, duration > 0, dbfs > settings.thresholdDBFS else {
            reset()
            return false
        }
        elapsed = min(settings.requiredDuration, elapsed + duration)
        isWarning = elapsed + 1e-9 >= settings.requiredDuration
        return isWarning
    }

    public mutating func reset() {
        elapsed = 0
        isWarning = false
    }
}
