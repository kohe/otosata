import Foundation

/// A display-only comparison against a fixed reference. Never filters audio
/// or classifies voices. The baseline stays fixed until explicitly measured again.
public struct AmbientChangeDetector {
    public static let defaultBaselineDBFS = -45.0
    public static let calibrationDuration = 5.0
    public static let minimumDisplayDBFS = -65.0
    public private(set) var baselineDBFS: Double?
    public private(set) var calibrationProgress = 0.0
    public private(set) var increaseDB = 0.0
    public private(set) var activity = 0.0
    private var samples: [Double] = []
    private var startedAt: Double?
    private var lastTime: Double?
    private var lastSampleBucket: Int?

    /// nil explicitly starts a measurement; ordinary monitoring uses a fixed reference.
    public init(baselineDBFS: Double? = Self.defaultBaselineDBFS) {
        if let baselineDBFS {
            self.baselineDBFS = baselineDBFS.isFinite ? min(0, max(-85, baselineDBFS)) : Self.defaultBaselineDBFS
            calibrationProgress = 1
        }
        samples.reserveCapacity(64)
    }

    public mutating func consume(dbfs: Double, backgroundSample: Double, now: Double, marginDB: Double = 6) {
        guard dbfs.isFinite, backgroundSample.isFinite, now.isFinite, now >= 0,
              now < Double(Int.max) / 10 - 1 else { return }
        if let lastTime, now < lastTime { return }
        if baselineDBFS == nil, let lastTime, now - lastTime > 0.5 { reset(baselineDBFS: nil) }
        lastTime = now
        if baselineDBFS == nil {
            if startedAt == nil { startedAt = now }
            let bucket = Int(floor(now * 10 + 1e-6))
            if bucket != lastSampleBucket {
                if samples.count < 64 { samples.append(min(0, max(-120, backgroundSample))) }
                lastSampleBucket = bucket
            }
            calibrationProgress = min(1, max(0, (now - startedAt!) / Self.calibrationDuration))
            guard calibrationProgress >= 1, samples.count >= 20 else { return }
            // The lower fifth avoids treating occasional loud sounds as the room baseline.
            let sorted = samples.sorted()
            baselineDBFS = max(-85, sorted[Int(Double(sorted.count - 1) * 0.2)])
            samples.removeAll(keepingCapacity: true)
        }
        let margin = marginDB.isFinite ? min(20, max(3, marginDB)) : 6
        increaseDB = max(0, dbfs - baselineDBFS!)
        // Even a large relative jump from digital silence must not light up tiny inputs.
        let absoluteWeight = min(1, max(0, (dbfs - Self.minimumDisplayDBFS) / 5))
        let relativeWeight = min(1, max(0, (increaseDB - margin) / 18))
        activity = absoluteWeight * relativeWeight
    }

    public func activationThresholdDBFS(marginDB: Double) -> Double {
        guard let baselineDBFS else { return 0 } // No alert while learning the background.
        let margin = marginDB.isFinite ? min(20, max(3, marginDB)) : 6
        return min(0, max(Self.minimumDisplayDBFS, baselineDBFS + margin))
    }

    public mutating func reset(baselineDBFS: Double? = Self.defaultBaselineDBFS) {
        self = AmbientChangeDetector(baselineDBFS: baselineDBFS)
    }
}
