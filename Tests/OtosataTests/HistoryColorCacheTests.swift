import AppKit
import XCTest
import OtosataCore
@testable import Otosata

final class HistoryColorCacheTests: XCTestCase {
    private let a = SoundColor(hue: 0.6, intensity: 0.2)
    private let b = SoundColor(hue: 0.3, intensity: 0.5)
    private let c = SoundColor(hue: 0.1, intensity: 0.9)

    private func assertMatchesFresh(_ colors: [CGColor], _ samples: [SoundColor?], theme: DisplayTheme,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let fresh = samples.map { sample in
            sample.map { theme.historyColor(for: $0).cgColor }
                ?? NSColor.clear.cgColor
        }
        XCTAssertEqual(colors, fresh, file: file, line: line)
    }

    func testAdvancingOneSampleReusesPastCGColors() {
        var cache = HistoryColorCache()
        let before = cache.colors(for: [a,b,c], revision: 3, theme: .color)
        let samples: [SoundColor?] = [b,c,a]
        let after = cache.colors(for: samples, revision: 4, theme: .color)
        XCTAssertTrue(before[1] === after[0])
        XCTAssertTrue(before[2] === after[1])
        assertMatchesFresh(after, samples, theme: .color)
    }

    func testSameBucketUpdateOnlyChangesTheTail() {
        var cache = HistoryColorCache()
        let before = cache.colors(for: [a,b,c], revision: 3, theme: .color)
        let samples: [SoundColor?] = [a,b,a]
        let after = cache.colors(for: samples, revision: 3, theme: .color)
        XCTAssertTrue(before[0] === after[0])
        XCTAssertTrue(before[1] === after[1])
        assertMatchesFresh(after, samples, theme: .color)
    }

    func testThemeSwitchAndSwitchBackPreserveTheFeatures() {
        var cache = HistoryColorCache()
        let samples: [SoundColor?] = [a,nil,c]
        let color = cache.colors(for: samples, revision: 3, theme: .color)
        let gray = cache.colors(for: samples, revision: 3, theme: .grayscale)
        assertMatchesFresh(gray, samples, theme: .grayscale)
        XCTAssertEqual(gray[1].alpha, 0)
        XCTAssertEqual(cache.colors(for: samples, revision: 3, theme: .color), color)
    }

    func testTimelineReplacementRollbackAndResizeDoNotReuseStaleColors() {
        var cache = HistoryColorCache()
        _ = cache.colors(for: [a,b,c], revision: 300, theme: .color)
        for revision in [300,0,1000] {
            let samples: [SoundColor?] = [c,nil,b]
            assertMatchesFresh(cache.colors(for: samples, revision: revision, theme: .color), samples, theme: .color)
        }
        XCTAssertTrue(cache.colors(for: [], revision: 0, theme: .color).isEmpty)
        let samples: [SoundColor?] = [a,nil,c,b]
        assertMatchesFresh(cache.colors(for: samples, revision: 1, theme: .grayscale), samples, theme: .grayscale)
    }

    func testLongGapClearsOldColorsAndKeepsCapacity() {
        var cache = HistoryColorCache()
        _ = cache.colors(for: Array(repeating: a, count: 600), revision: 600, theme: .color)
        var samples = [SoundColor?](repeating: nil, count: 600)
        samples[599] = b
        let colors = cache.colors(for: samples, revision: 1600, theme: .color)
        XCTAssertEqual(colors.count, 600)
        XCTAssertTrue(colors.dropLast().allSatisfy { $0.alpha == 0 })
        assertMatchesFresh(colors, samples, theme: .color)
    }
}
