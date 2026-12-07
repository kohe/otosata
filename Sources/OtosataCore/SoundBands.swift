import Foundation

/// Relative RMS contribution in 80–500 Hz, 500–2000 Hz and 2000–12000 Hz.
/// These are display features, not calibrated sound pressure or sound categories.
public struct SoundBands: Equatable {
    public var low: Double
    public var mid: Double
    public var high: Double
    public init(low: Double = 0, mid: Double = 0, high: Double = 0) {
        self.low = low; self.mid = mid; self.high = high
    }
}

/// Reuses the existing bounded histories, interpolation and discontinuity handling.
public struct BandTimeline {
    public private(set) var low = SoundTimeline(hue: 0.60)
    public private(set) var mid = SoundTimeline(hue: 1.0 / 3)
    public private(set) var high = SoundTimeline(hue: 1.0 / 12)
    public init() {}
    public var current: SoundBands {
        SoundBands(low: low.current.intensity, mid: mid.current.intensity, high: high.current.intensity)
    }
    public mutating func consume(_ bands: SoundBands, activity: Double, now: Double) {
        // Keep hues fixed. Total sound activity gates brightness, each band's RMS
        // contribution determines its strength; multiple bands can light together.
        low.consume(dbfs: -120, centroidHz: nil, now: now, activity: activity * bands.low)
        mid.consume(dbfs: -120, centroidHz: nil, now: now, activity: activity * bands.mid)
        high.consume(dbfs: -120, centroidHz: nil, now: now, activity: activity * bands.high)
    }
    public mutating func breakContinuity() {
        low.breakContinuity(); mid.breakContinuity(); high.breakContinuity()
    }
}
