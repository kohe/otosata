import XCTest
@testable import OtosataCore

final class VolumeTests: XCTestCase {
    func testSilenceAndInvalidInputAreFinite() {
        XCTAssertEqual(VolumeLevel.rms(samples: [Float]()), 0)
        XCTAssertEqual(VolumeLevel.dbfs(rms: 0), -120)
        for value in [Double.nan, .infinity, -.infinity, -1] {
            XCTAssertEqual(VolumeLevel.dbfs(rms: value), -120)
        }
        XCTAssertEqual(VolumeLevel.rms(samples: [Float.nan, .infinity]), 0)
    }

    func testRMSAndDBFSReferenceLevels() {
        XCTAssertEqual(VolumeLevel.rms(samples: [1, -1, 1, -1]), 1)
        XCTAssertEqual(VolumeLevel.dbfs(rms: 1), 0)
        XCTAssertEqual(VolumeLevel.dbfs(rms: 0.5), -6.0206, accuracy: 0.0001)
        XCTAssertEqual(VolumeLevel.dbfs(rms: 0.1), -20, accuracy: 0.0001)
        XCTAssertEqual(VolumeLevel.dbfs(rms: 2), 0)
        XCTAssertEqual(VolumeLevel.dbfs(rms: 1e-10), -120)
    }

    func testLiveAudioCalculationStereoAndInterleaved() {
        var left: [Float] = [0.5, 0.5, 0.5, 0.5]
        var right: [Float] = [-0.5, -0.5, -0.5, -0.5]
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                let channels = [l.baseAddress!, r.baseAddress!]
                channels.withUnsafeBufferPointer {
                    XCTAssertEqual(VolumeLevel.rms(channelData: $0.baseAddress!, channelCount: 2, frameCount: 4, stride: 1), 0.5)
                }
            }
        }
        var interleaved: [Float] = [1, 0, -1, 0, 1, 0, -1, 0]
        interleaved.withUnsafeMutableBufferPointer { buffer in
            let channels = [buffer.baseAddress!, buffer.baseAddress! + 1]
            channels.withUnsafeBufferPointer {
                XCTAssertEqual(VolumeLevel.rms(channelData: $0.baseAddress!, channelCount: 2, frameCount: 4, stride: 2), 1 / sqrt(2), accuracy: 0.00001)
                XCTAssertEqual(VolumeLevel.rms(channelData: $0.baseAddress!, channelCount: 2, frameCount: 0, stride: 1), 0)
            }
        }
    }

    func testBriefWarningRemainsVisibleAndResetClearsIt() {
        var indicator = WarningIndicator()
        XCTAssertFalse(indicator.update(triggered: false, now: 10))
        XCTAssertTrue(indicator.update(triggered: true, now: 10))
        XCTAssertTrue(indicator.update(triggered: false, now: 10.9))
        XCTAssertFalse(indicator.update(triggered: false, now: 11))
        XCTAssertTrue(indicator.update(triggered: true, now: 12))
        indicator.reset()
        XCTAssertFalse(indicator.update(triggered: false, now: 12.1))
    }

    func testSineWaveRMS() {
        let samples = (0..<4800).map { Float(sin(2 * Double.pi * 1000 * Double($0) / 48000)) }
        let rms = VolumeLevel.rms(samples: samples)
        XCTAssertEqual(rms, 1 / sqrt(2), accuracy: 0.00001)
        XCTAssertEqual(VolumeLevel.dbfs(rms: rms), -3.0103, accuracy: 0.0001)
    }

    func testWarningNeedsContinuousDurationAndClearsBelowThreshold() {
        var detector = ThresholdDetector()
        let settings = MonitorSettings(thresholdDBFS: -30, requiredDuration: 0.5)
        XCTAssertFalse(detector.consume(dbfs: -20, duration: 0.2, settings: settings))
        XCTAssertFalse(detector.consume(dbfs: -20, duration: 0.2, settings: settings))
        XCTAssertTrue(detector.consume(dbfs: -20, duration: 0.1, settings: settings))
        XCTAssertTrue(detector.consume(dbfs: -20, duration: 0.2, settings: settings))
        XCTAssertFalse(detector.consume(dbfs: -31, duration: 0.1, settings: settings))
        XCTAssertEqual(detector.elapsed, 0)
        XCTAssertFalse(detector.consume(dbfs: -20, duration: 0.2, settings: settings))
    }

    func testEqualityAndInterruptedSoundNeverTrigger() {
        var detector = ThresholdDetector()
        let settings = MonitorSettings()
        for _ in 0..<100 {
            XCTAssertFalse(detector.consume(dbfs: -20, duration: 0.4, settings: settings))
            XCTAssertFalse(detector.consume(dbfs: -30, duration: 0.1, settings: settings))
        }
    }

    func testInvalidDurationAndResetClearWarning() {
        var detector = ThresholdDetector()
        let settings = MonitorSettings()
        for duration in [0.0, -1, .nan, .infinity] {
            XCTAssertTrue(detector.consume(dbfs: -10, duration: 1, settings: settings))
            XCTAssertFalse(detector.consume(dbfs: -10, duration: duration, settings: settings))
        }
        XCTAssertTrue(detector.consume(dbfs: -10, duration: 1, settings: settings))
        XCTAssertFalse(detector.consume(dbfs: .nan, duration: 0.1, settings: settings))
        detector.reset()
        XCTAssertFalse(detector.isWarning)
        XCTAssertEqual(detector.elapsed, 0)
    }

    func testSensitivityAndDurationSettings() {
        var detector = ThresholdDetector()
        XCTAssertTrue(detector.consume(dbfs: -40, duration: 0.5, settings: MonitorSettings(thresholdDBFS: -50)))
        detector.reset()
        XCTAssertFalse(detector.consume(dbfs: -40, duration: 0.5, settings: MonitorSettings(thresholdDBFS: -30)))
        XCTAssertEqual(MonitorSettings(thresholdDBFS: -100, requiredDuration: 100), MonitorSettings(thresholdDBFS: -85, requiredDuration: 3))
        XCTAssertEqual(MonitorSettings(thresholdDBFS: .nan, requiredDuration: .infinity), MonitorSettings())
    }

    func testRealBufferDurationsReachBoundaryWithoutTimerRounding() {
        var detector = ThresholdDetector()
        let settings = MonitorSettings(requiredDuration: 0.5)
        for _ in 0..<23 {
            XCTAssertFalse(detector.consume(dbfs: -10, duration: 1024 / 48000, settings: settings))
        }
        XCTAssertTrue(detector.consume(dbfs: -10, duration: 1024 / 48000, settings: settings))
    }
}
