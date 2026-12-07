import XCTest
@testable import OtosataCore

final class SoundBandTests: XCTestCase {
    private func analyze(_ tones: [(Double, Double)], sampleRate: Double = 48000) -> SoundBands {
        let analyzer = SpectrumAnalyzer()
        var samples = (0..<1024).map { index in
            Float(tones.reduce(0.0) { $0 + $1.1 * sin(2 * .pi * $1.0 * Double(index) / sampleRate) })
        }
        samples.withUnsafeMutableBufferPointer { data in
            [data.baseAddress!].withUnsafeBufferPointer {
                analyzer.consume(channelData: $0.baseAddress!, channelCount: 1, frameCount: 1024,
                                 stride: 1, sampleRate: sampleRate, dbfs: tones.isEmpty ? -120 : -12, now: 1)
            }
        }
        return analyzer.bands
    }

    func testTonesAreSeparatedAtCommonSampleRates() {
        for rate in [44100.0, 48000.0] {
            let low = analyze([(200, 0.3)], sampleRate: rate)
            let mid = analyze([(1000, 0.3)], sampleRate: rate)
            let high = analyze([(5000, 0.3)], sampleRate: rate)
            XCTAssertGreaterThan(low.low, 0.99)
            XCTAssertLessThan(low.mid, 0.02)
            XCTAssertLessThan(low.high, 0.02)
            XCTAssertGreaterThan(mid.mid, 0.99)
            XCTAssertLessThan(mid.low, 0.02)
            XCTAssertGreaterThan(high.high, 0.99)
            XCTAssertLessThan(high.mid, 0.02)
        }
    }

    func testSimultaneousLowAndHighRemainVisibleAndSilenceIsEmpty() {
        let bands = analyze([(187.5, 0.25), (6000, 0.25)])
        XCTAssertEqual(bands.low, sqrt(0.5), accuracy: 0.02)
        XCTAssertEqual(bands.high, sqrt(0.5), accuracy: 0.02)
        XCTAssertLessThan(bands.mid, 0.02)
        XCTAssertEqual(analyze([]), SoundBands())
        let quieter = analyze([(187.5, 0.025), (6000, 0.025)])
        XCTAssertEqual(quieter.low, bands.low, accuracy: 0.001)
    }

    func testBandHistoriesKeepFixedColorsFadeAndBreakTogether() {
        var timeline = BandTimeline()
        for tick in 0..<100 {
            timeline.consume(SoundBands(low: 0.7, high: 0.7), activity: 1, now: Double(tick) / 10)
        }
        XCTAssertGreaterThan(timeline.current.low, 0.69)
        XCTAssertGreaterThan(timeline.current.high, 0.69)
        XCTAssertEqual(timeline.current.mid, 0)
        XCTAssertEqual(timeline.low.current.hue, 0.60)
        XCTAssertEqual(timeline.high.current.hue, 1.0 / 12)
        for tick in 100..<200 {
            timeline.consume(SoundBands(low: 1, mid: 1, high: 1), activity: 0, now: Double(tick) / 10)
        }
        XCTAssertEqual(timeline.current, SoundBands())
        timeline.breakContinuity()
        timeline.consume(SoundBands(mid: 1), activity: 1, now: 22)
        for history in [timeline.low.history, timeline.mid.history, timeline.high.history] {
            XCTAssertEqual(history.count, 600)
            XCTAssertNil(history[598])
            XCTAssertNotNil(history[599])
        }
    }
}
