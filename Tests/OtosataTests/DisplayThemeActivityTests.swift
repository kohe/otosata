import XCTest
import OtosataCore
@testable import Otosata

final class DisplayThemeActivityTests: XCTestCase {
    func testQuietInputAddsNoColorInEitherTheme() {
        for theme in DisplayTheme.allCases {
            for hue in [0.0, 0.3, 0.65] {
                let sample = SoundColor(hue: hue, intensity: 0)
                XCTAssertEqual(theme.historyColor(for: sample).alphaComponent, 0)
                XCTAssertEqual(theme.backgroundColor(for: sample).alphaComponent, 0)
            }
        }
    }

    func testProminentChangesRemainVisibleInEitherTheme() {
        for theme in DisplayTheme.allCases {
            let small = SoundColor(hue: 0.3, intensity: 0.2)
            let large = SoundColor(hue: 0.3, intensity: 0.8)
            XCTAssertGreaterThan(theme.historyColor(for: large).alphaComponent, theme.historyColor(for: small).alphaComponent)
            XCTAssertGreaterThan(theme.backgroundColor(for: large).alphaComponent, 0)
        }
    }

    func testSelectedOpacityKeepsTheQuietTailSmoothInEitherTheme() {
        for theme in DisplayTheme.allCases {
            let sound = SoundColor(hue: 0.3, intensity: 0.7)
            XCTAssertEqual(theme.backgroundColor(for: sound).alphaComponent, 0.3, accuracy: 0.0001)
            XCTAssertEqual(theme.backgroundColor(for: sound, opacity: 0.5).alphaComponent, 0.5, accuracy: 0.0001)
            let tail = SoundColor(hue: 0.3, intensity: 0.1)
            XCTAssertEqual(theme.backgroundColor(for: tail, opacity: 0.3).alphaComponent, 0.15, accuracy: 0.0001)
        }
    }
}
