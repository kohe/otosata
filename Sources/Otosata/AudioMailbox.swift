import AVFoundation
import OtosataCore
import os

/// A fixed-size mailbox: no audio is retained and no UI work is queued by the tap.
/// The UI holds the lock only to copy a few scalars. If busy, the tap skips a
/// buffer and resets continuity next time instead of blocking the audio thread.
final class AudioMailbox: @unchecked Sendable {
    struct Snapshot {
        var rms = 0.0
        var dbfs = VolumeLevel.floorDBFS
        var centroidHz: Double?
        var visualDBFS = VolumeLevel.floorDBFS
        var visualCentroidHz: Double?
        var visualBands = SoundBands()
        var warning = false
        var progress = 0.0
        var lastUpdate: TimeInterval = 0
        var lastNonzeroUpdate: TimeInterval = 0
    }
    private struct State {
        var snapshot = Snapshot()
        var detector = ThresholdDetector()
        var settings: MonitorSettings
        var previousEnd: TimeInterval = 0
        var nextSampleTime: AVAudioFramePosition?
        var warningSinceRead = false
        var visualPeakDBFS = VolumeLevel.floorDBFS
        var visualPeakCentroidHz: Double?
        var visualPeakBands = SoundBands()
    }
    private let state: OSAllocatedUnfairLock<State>
    private let spectrum = SpectrumAnalyzer()

    init(settings: MonitorSettings) {
        state = OSAllocatedUnfairLock(initialState: State(settings: settings))
    }

    func consume(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
        guard let channels = buffer.floatChannelData,
              buffer.frameLength > 0, buffer.format.channelCount > 0,
              buffer.format.sampleRate > 0 else { return }
        let rms = VolumeLevel.rms(channelData: channels,
                                  channelCount: Int(buffer.format.channelCount),
                                  frameCount: Int(buffer.frameLength), stride: Int(buffer.stride))
        let level = VolumeLevel.dbfs(rms: rms)
        let duration = Double(buffer.frameLength) / buffer.format.sampleRate
        let now = ProcessInfo.processInfo.systemUptime
        spectrum.consume(channelData: channels, channelCount: Int(buffer.format.channelCount),
                         frameCount: Int(buffer.frameLength), stride: Int(buffer.stride),
                         sampleRate: buffer.format.sampleRate, dbfs: level, now: now)
        _ = state.withLockIfAvailable { value in
            // Discontinuities (including skipped buffers) cannot count as sustained sound.
            if (time.isSampleTimeValid && value.nextSampleTime != nil && time.sampleTime != value.nextSampleTime!)
                || (value.previousEnd > 0 && now - value.previousEnd > duration * 1.8 + 0.02) {
                value.detector.reset()
            }
            value.previousEnd = now
            value.nextSampleTime = time.isSampleTimeValid ? time.sampleTime + AVAudioFramePosition(buffer.frameLength) : nil
            let warning = value.detector.consume(dbfs: level, duration: duration, settings: value.settings)
            value.warningSinceRead = value.warningSinceRead || warning
            if level > value.visualPeakDBFS {
                value.visualPeakDBFS = level
                value.visualPeakCentroidHz = spectrum.centroidHz
                value.visualPeakBands = spectrum.bands
            }
            value.snapshot = Snapshot(rms: rms, dbfs: level, centroidHz: spectrum.centroidHz, warning: warning,
                                      progress: value.detector.elapsed / value.settings.requiredDuration,
                                      lastUpdate: now,
                                      lastNonzeroUpdate: rms > 0 ? now : value.snapshot.lastNonzeroUpdate)
        }
    }

    func updateSettings(_ settings: MonitorSettings) {
        state.withLock {
            $0.settings = settings
            $0.detector.reset()
            $0.snapshot.warning = false
            $0.warningSinceRead = false
            $0.snapshot.progress = 0
        }
    }

    func snapshot() -> Snapshot {
        state.withLock {
            var result = $0.snapshot
            result.visualDBFS = $0.visualPeakDBFS
            result.visualCentroidHz = $0.visualPeakCentroidHz
            result.visualBands = $0.visualPeakBands
            $0.visualPeakBands = SoundBands()
            $0.visualPeakDBFS = VolumeLevel.floorDBFS
            $0.visualPeakCentroidHz = nil
            result.warning = result.warning || $0.warningSinceRead
            $0.warningSinceRead = false
            return result
        }
    }
}
