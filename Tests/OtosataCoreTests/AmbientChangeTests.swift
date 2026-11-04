import XCTest
@testable import OtosataCore

final class AmbientChangeTests: XCTestCase {
    func testDefaultReferenceIsReadyImmediatelyAndNeverLearnsALoudRoom() {
        var detector = AmbientChangeDetector()
        XCTAssertEqual(detector.baselineDBFS, -45)
        XCTAssertEqual(detector.calibrationProgress, 1)
        XCTAssertEqual(detector.activationThresholdDBFS(marginDB: 6), -39)
        for tick in 0...600 {
            detector.consume(dbfs: -20, backgroundSample: -20, now: Double(tick) / 10)
            XCTAssertEqual(detector.baselineDBFS, -45)
            XCTAssertEqual(detector.activity, 1)
        }
    }

    func testDefaultReferenceSuppressesSmallInputsAndShowsLargerOnes() {
        var detector = AmbientChangeDetector()
        detector.consume(dbfs: -50, backgroundSample: -50, now: 0)
        XCTAssertEqual(detector.activity, 0)
        detector.consume(dbfs: -40, backgroundSample: -40, now: 0.1)
        XCTAssertEqual(detector.activity, 0)
        detector.consume(dbfs: -30, backgroundSample: -30, now: 0.2)
        XCTAssertGreaterThan(detector.activity, 0)
    }

    func testResetUsesTheSelectedReferenceAndCancelsAnIncompleteMeasurement() {
        var detector = AmbientChangeDetector(baselineDBFS: nil)
        detector.consume(dbfs: -25, backgroundSample: -25, now: 0)
        detector.reset(baselineDBFS: -55)
        XCTAssertEqual(detector.baselineDBFS, -55)
        XCTAssertEqual(detector.calibrationProgress, 1)
        detector.consume(dbfs: -50, backgroundSample: -50, now: 0.1)
        XCTAssertEqual(detector.activity, 0)
        detector.reset()
        XCTAssertEqual(detector.baselineDBFS, AmbientChangeDetector.defaultBaselineDBFS)
    }

    private func calibrated(_ level: Double = -50) -> AmbientChangeDetector {
        var detector = AmbientChangeDetector(baselineDBFS: nil)
        for tick in 0...50 {
            detector.consume(dbfs: level, backgroundSample: level, now: Double(tick) / 10)
        }
        return detector
    }

    func testCalibrationNeedsFiveSecondsAndSuppressesOutputUntilReady() {
        var detector = AmbientChangeDetector(baselineDBFS: nil)
        XCTAssertEqual(detector.activationThresholdDBFS(marginDB: 6), 0)
        for tick in 0..<50 {
            detector.consume(dbfs: -20, backgroundSample: -50, now: Double(tick) / 10)
            XCTAssertNil(detector.baselineDBFS)
            XCTAssertEqual(detector.activity, 0)
        }
        detector.consume(dbfs: -50, backgroundSample: -50, now: 5)
        XCTAssertEqual(detector.baselineDBFS, -50)
        XCTAssertEqual(detector.calibrationProgress, 1)
        XCTAssertEqual(detector.activationThresholdDBFS(marginDB: 6), -44)
    }

    func testOccasionalLoudSamplesDoNotBecomeTheBackground() {
        var detector = AmbientChangeDetector(baselineDBFS: nil)
        for tick in 0...50 {
            let level = tick.isMultiple(of: 4) ? -20.0 : -50.0
            detector.consume(dbfs: level, backgroundSample: level, now: Double(tick) / 10)
        }
        XCTAssertEqual(detector.baselineDBFS, -50)
    }

    func testSmallJitterIsSuppressedButProminentChangesAreVisible() {
        var detector = calibrated()
        for tick in 1...20 {
            let level = -50 + 2 * sin(Double(tick))
            detector.consume(dbfs: level, backgroundSample: level, now: 5 + Double(tick) / 10)
            XCTAssertEqual(detector.activity, 0)
        }
        detector.consume(dbfs: -35, backgroundSample: -35, now: 7.1)
        XCTAssertEqual(detector.increaseDB, 15)
        XCTAssertGreaterThan(detector.activity, 0)
    }

    func testSensitivityChangesBrightnessWithoutChangingTheReference() {
        var detector = calibrated()
        detector.consume(dbfs: -35, backgroundSample: -35, now: 5.1, marginDB: 3)
        let highSensitivity = detector.activity
        detector.consume(dbfs: -35, backgroundSample: -35, now: 5.2, marginDB: 10)
        XCTAssertLessThan(detector.activity, highSensitivity)
        detector.consume(dbfs: -35, backgroundSample: -35, now: 5.3, marginDB: 20)
        XCTAssertEqual(detector.activity, 0)
        XCTAssertEqual(detector.baselineDBFS, -50)
    }

    func testLargeRelativeChangesOfVeryTinyInputsRemainSuppressed() {
        var detector = calibrated(-110)
        XCTAssertEqual(detector.baselineDBFS, -85)
        detector.consume(dbfs: -68, backgroundSample: -68, now: 5.1)
        XCTAssertGreaterThan(detector.increaseDB, 6)
        XCTAssertEqual(detector.activity, 0)
        XCTAssertEqual(detector.activationThresholdDBFS(marginDB: 6), -65)
        detector.consume(dbfs: -64, backgroundSample: -64, now: 5.2)
        XCTAssertGreaterThan(detector.activity, 0)
        XCTAssertLessThan(detector.activity, 0.3)
    }

    func testSustainedLoudSoundIsNotSilentlyAbsorbedIntoTheReference() {
        var detector = calibrated()
        for tick in 1...600 {
            detector.consume(dbfs: -20, backgroundSample: -20, now: 5 + Double(tick) / 10)
        }
        XCTAssertEqual(detector.baselineDBFS, -50)
        XCTAssertEqual(detector.activity, 1)
        detector.reset(baselineDBFS: nil)
        XCTAssertNil(detector.baselineDBFS)
        XCTAssertEqual(detector.activity, 0)
    }

    func testInputGapDuringCalibrationRestartsTheMeasurement() {
        var detector = AmbientChangeDetector(baselineDBFS: nil)
        for tick in 0...10 {
            detector.consume(dbfs: -50, backgroundSample: -50, now: Double(tick) / 10)
        }
        detector.consume(dbfs: -40, backgroundSample: -40, now: 3)
        XCTAssertEqual(detector.calibrationProgress, 0)
        XCTAssertNil(detector.baselineDBFS)
        for tick in 1...50 {
            detector.consume(dbfs: -40, backgroundSample: -40, now: 3 + Double(tick) / 10)
        }
        XCTAssertEqual(detector.baselineDBFS, -40)
    }

    func testInvalidSamplesAndBackwardTimeDoNotCorruptTheReference() {
        var detector = AmbientChangeDetector(baselineDBFS: nil)
        detector.consume(dbfs: .nan, backgroundSample: -50, now: 0)
        detector.consume(dbfs: -50, backgroundSample: .infinity, now: 0)
        detector.consume(dbfs: -50, backgroundSample: -50, now: .infinity)
        XCTAssertNil(detector.baselineDBFS)
        detector = calibrated()
        detector.consume(dbfs: -10, backgroundSample: -10, now: 4)
        XCTAssertEqual(detector.activity, 0)
        XCTAssertEqual(detector.baselineDBFS, -50)
    }

    func testQuietActivityDoesNotChangeHueAndFadesToZero() {
        var timeline = SoundTimeline()
        for tick in 0..<100 {
            timeline.consume(dbfs: -45, centroidHz: Double(100 + tick * 50), now: Double(tick) / 10, activity: 0)
        }
        XCTAssertEqual(timeline.current.intensity, 0)
        XCTAssertEqual(timeline.current.hue, SoundColor().hue)
        for tick in 100..<150 { timeline.consume(dbfs: -20, centroidHz: 1000, now: Double(tick) / 10, activity: 1) }
        XCTAssertGreaterThan(timeline.current.intensity, 0.9)
        for tick in 150..<230 { timeline.consume(dbfs: -45, centroidHz: 5000, now: Double(tick) / 10, activity: 0) }
        XCTAssertEqual(timeline.current.intensity, 0)
    }

    func testZeroDBFSThresholdDisablesWarningsWhileCalibrating() {
        var detector = ThresholdDetector()
        XCTAssertFalse(detector.consume(dbfs: 0, duration: 10, settings: MonitorSettings(thresholdDBFS: 0)))
    }
}
