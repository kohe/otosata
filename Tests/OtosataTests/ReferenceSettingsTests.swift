import XCTest
import OtosataCore
@testable import Otosata

final class ReferenceSettingsTests: XCTestCase {
    @MainActor
    func testNewInstallUsesFixedReferenceAndDoesNotStartMeasurementWhilePaused() {
        let defaults = UserDefaults(suiteName: "OtosataTests.Reference.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        XCTAssertEqual(model.backgroundDBFS, AmbientChangeDetector.defaultBaselineDBFS)
        XCTAssertFalse(model.usesCustomBaseline)
        XCTAssertNil(model.customBaselineDBFS)
        model.measureBackground()
        XCTAssertEqual(model.backgroundDBFS, AmbientChangeDetector.defaultBaselineDBFS)
    }

    @MainActor
    func testSavedReferenceAndModeSurviveRelaunchAndStandardCanBeRestored() {
        let defaults = UserDefaults(suiteName: "OtosataTests.Reference.\(UUID().uuidString)")!
        defaults.set(-55.0, forKey: "customBaselineDBFS")
        defaults.set(true, forKey: "usesCustomBaseline")
        let model = MonitorModel(defaults: defaults)
        XCTAssertEqual(model.backgroundDBFS, -55)
        XCTAssertTrue(model.usesCustomBaseline)
        model.useStandardBaseline()
        let standard = MonitorModel(defaults: defaults)
        XCTAssertEqual(standard.backgroundDBFS, AmbientChangeDetector.defaultBaselineDBFS)
        XCTAssertEqual(standard.customBaselineDBFS, -55)
        XCTAssertFalse(standard.usesCustomBaseline)
        standard.useSavedBaseline()
        let restored = MonitorModel(defaults: defaults)
        XCTAssertEqual(restored.backgroundDBFS, -55)
        XCTAssertTrue(restored.usesCustomBaseline)
    }

    @MainActor
    func testInvalidSavedReferenceFallsBackToStandard() {
        let defaults = UserDefaults(suiteName: "OtosataTests.Reference.\(UUID().uuidString)")!
        defaults.set(true, forKey: "usesCustomBaseline")
        for value in [Double.nan, .infinity, -100, 5] {
            defaults.set(value, forKey: "customBaselineDBFS")
            let model = MonitorModel(defaults: defaults)
            XCTAssertNil(model.customBaselineDBFS)
            XCTAssertFalse(model.usesCustomBaseline)
            XCTAssertEqual(model.backgroundDBFS, AmbientChangeDetector.defaultBaselineDBFS)
        }
    }
}
