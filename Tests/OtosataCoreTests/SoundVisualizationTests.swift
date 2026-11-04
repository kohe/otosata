import XCTest
@testable import OtosataCore

final class SoundVisualizationTests: XCTestCase {
    private func analyze(frequency: Double, rightFrequency: Double? = nil, rightAmplitude: Double = 0) -> Double? {
        let analyzer = SpectrumAnalyzer()
        var left = (0..<1024).map { Float(0.25 * sin(2 * .pi * frequency * Double($0) / 48000)) }
        var right = (0..<1024).map { Float(rightAmplitude * sin(2 * .pi * (rightFrequency ?? frequency) * Double($0) / 48000)) }
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                [l.baseAddress!, r.baseAddress!].withUnsafeBufferPointer {
                    analyzer.consume(channelData: $0.baseAddress!, channelCount: 2, frameCount: 1024,
                                     stride: 1, sampleRate: 48000, dbfs: -12, now: 1)
                }
            }
        }
        return analyzer.centroidHz
    }

    func testCentroidTracksLowAndHighSyntheticTones() throws {
        XCTAssertEqual(try XCTUnwrap(analyze(frequency: 468.75)), 468.75, accuracy: 5)
        XCTAssertEqual(try XCTUnwrap(analyze(frequency: 6000)), 6000, accuracy: 5)
    }

    func testLoudestChannelAndOppositePhaseDoNotCancel() throws {
        XCTAssertEqual(try XCTUnwrap(analyze(frequency: 468.75, rightAmplitude: -0.25)), 468.75, accuracy: 5)
        XCTAssertEqual(try XCTUnwrap(analyze(frequency: 468.75, rightFrequency: 3000, rightAmplitude: 0.75)), 3000, accuracy: 5)
    }

    func testSilenceHasNoSpectralClaimAndSmallBuffersAccumulate() throws {
        let analyzer = SpectrumAnalyzer()
        for tick in 0..<8 {
            var data = (0..<128).map { Float(0.5 * sin(2 * .pi * 1500 * Double(tick * 128 + $0) / 48000)) }
            data.withUnsafeMutableBufferPointer { samples in
                [samples.baseAddress!].withUnsafeBufferPointer { channels in
                    analyzer.consume(channelData: channels.baseAddress!, channelCount: 1, frameCount: 128,
                                     stride: 1, sampleRate: 48000, dbfs: -6, now: Double(tick) / 10)
                    if tick < 7 { XCTAssertNil(analyzer.centroidHz) }
                }
            }
        }
        XCTAssertEqual(try XCTUnwrap(analyzer.centroidHz), 1500, accuracy: 5)
        var silence: [Float] = [0]
        silence.withUnsafeMutableBufferPointer { samples in
            [samples.baseAddress!].withUnsafeBufferPointer { channels in
                analyzer.consume(channelData: channels.baseAddress!, channelCount: 1, frameCount: 1,
                                 stride: 1, sampleRate: 48000, dbfs: -120, now: 1)
            }
        }
        XCTAssertNil(analyzer.centroidHz)
    }

    func testColorChangesGraduallyAndIsIndependentOfWarningThreshold() {
        var timeline = SoundTimeline()
        timeline.consume(dbfs: -75, centroidHz: 150, now: 0)
        let before = timeline.current
        let after = timeline.consume(dbfs: -10, centroidHz: 6000, now: 0.1)
        XCTAssertGreaterThan(after.intensity, before.intensity)
        XCTAssertLessThan(after.intensity, 0.2) // no full-strip step or flash
        XCTAssertLessThan(abs(after.hue - before.hue), 0.1)
        for tick in 2...100 {
            timeline.consume(dbfs: -10, centroidHz: 6000, now: Double(tick) / 10)
        }
        XCTAssertGreaterThan(timeline.current.intensity, 0.99)
        XCTAssertLessThan(timeline.current.hue, 0.01)
    }

    func testNewestHistoryIsOnRightAndCapacityIsBounded() throws {
        var timeline = SoundTimeline()
        for tick in 0..<1000 {
            timeline.consume(dbfs: -20, centroidHz: 1000, now: Double(tick) / 10)
        }
        XCTAssertEqual(timeline.history.count, 600)
        XCTAssertEqual(try XCTUnwrap(timeline.history.last!), timeline.current)
        XCTAssertTrue(timeline.history.allSatisfy { $0 != nil })
    }

    func testOrdinaryTimerJitterDoesNotPunchHolesInContinuousHistory() {
        var timeline = SoundTimeline()
        // A steady 10 Hz timer can straddle neighboring 100 ms buckets.
        for tick in 0..<100 {
            let jitter = tick.isMultiple(of: 2) ? -0.005 : 0.005
            timeline.consume(dbfs: -25, centroidHz: 1000, now: 1 + Double(tick) / 10 + jitter)
        }
        let recent = timeline.history.suffix(99)
        XCTAssertTrue(recent.allSatisfy { $0 != nil }, "Normal timer jitter must not create transparent/black dots")
    }

    func testSmallSchedulingDelayInterpolatesColorsButExplicitPauseDoesNot() throws {
        var timeline = SoundTimeline()
        timeline.consume(dbfs: -20, centroidHz: 150, now: 1)
        let previous = timeline.current
        timeline.consume(dbfs: -10, centroidHz: 6000, now: 1.2)
        let interpolated = try XCTUnwrap(timeline.history[598])
        XCTAssertEqual(interpolated.hue, (previous.hue + timeline.current.hue) / 2, accuracy: 1e-9)
        XCTAssertEqual(interpolated.intensity, (previous.intensity + timeline.current.intensity) / 2, accuracy: 1e-9)
        timeline.breakContinuity()
        timeline.consume(dbfs: -20, centroidHz: 1000, now: 1.4)
        XCTAssertNil(timeline.history[598])
        timeline.consume(dbfs: -20, centroidHz: 1000, now: 2)
        XCTAssertNil(timeline.history[598]) // long unannounced input interruption
    }

    func testPauseCreatesTimeGapsInsteadOfInventingAudio() {
        var timeline = SoundTimeline()
        timeline.consume(dbfs: -20, centroidHz: 1000, now: 1)
        timeline.breakContinuity()
        timeline.consume(dbfs: -20, centroidHz: 1000, now: 3)
        XCTAssertNotNil(timeline.history[579])
        XCTAssertTrue(timeline.history[580..<599].allSatisfy { $0 == nil })
        XCTAssertNotNil(timeline.history[599])
        timeline.breakContinuity()
        timeline.consume(dbfs: -20, centroidHz: 1000, now: 100)
        XCTAssertTrue(timeline.history.dropLast().allSatisfy { $0 == nil })
    }

    func testInvalidFeatureValuesStayFiniteAndSilenceFades() {
        var timeline = SoundTimeline()
        for tick in 0..<20 { timeline.consume(dbfs: -10, centroidHz: 1000, now: Double(tick) / 10) }
        let hue = timeline.current.hue
        for tick in 20..<100 { timeline.consume(dbfs: .nan, centroidHz: .nan, now: Double(tick) / 10) }
        XCTAssertLessThan(timeline.current.intensity, 0.001)
        XCTAssertEqual(timeline.current.hue, hue)
        let current = timeline.current
        timeline.consume(dbfs: -10, centroidHz: 1000, now: .nan)
        XCTAssertEqual(timeline.current, current)
        timeline.consume(dbfs: -10, centroidHz: 1000, now: 0)
        XCTAssertEqual(timeline.current, current)
        timeline.clear()
        XCTAssertTrue(timeline.history.allSatisfy { $0 == nil })
    }
}
