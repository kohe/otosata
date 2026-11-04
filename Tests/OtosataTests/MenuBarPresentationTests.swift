import Combine
import XCTest
@testable import Otosata

final class MenuBarPresentationTests: XCTestCase {
    @MainActor
    func testLiveModelChangesDoNotInvalidateTheMenuPresentation() {
        let defaults = UserDefaults(suiteName: "OtosataTests.MenuBar.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        let menu = MenuBarPresentation(model: model)
        var invalidations = 0
        let subscription = menu.objectWillChange.sink { invalidations += 1 }
        for tick in 0..<100 {
            model.duration = 0.5 + Double(tick % 10) / 10
            model.sensitivityDB = Double(3 + tick % 18)
            model.theme = tick.isMultiple(of: 2) ? .color : .grayscale
            model.measureBackground()
        }
        XCTAssertEqual(invalidations, 0)
        XCTAssertEqual(menu.value.status, .paused)
        withExtendedLifetime(subscription) {}
    }

    @MainActor
    func testPreviewAvailabilityOnlyPublishesActualChanges() {
        let defaults = UserDefaults(suiteName: "OtosataTests.MenuBar.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        let menu = MenuBarPresentation(model: model)
        var invalidations = 0
        let subscription = menu.objectWillChange.sink { invalidations += 1 }
        XCTAssertTrue(menu.value.canPreview)
        model.showsMenuBarTint = false
        XCTAssertTrue(menu.value.canPreview)
        XCTAssertEqual(invalidations, 0)
        model.showsMenuBarBackground = false
        XCTAssertFalse(menu.value.canPreview)
        XCTAssertEqual(invalidations, 1)
        model.showsMenuBarTint = false
        model.showsMenuBarBackground = false
        XCTAssertEqual(invalidations, 1)
        model.showsMenuBarTint = true
        XCTAssertTrue(menu.value.canPreview)
        XCTAssertEqual(invalidations, 2)
        withExtendedLifetime(subscription) {}
    }

    @MainActor
    func testSeparateDisplaySettingsPersistWithThirtyPercentDefault() {
        let defaults = UserDefaults(suiteName: "OtosataTests.Display.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        XCTAssertEqual(model.menuBarOpacityPercent, 30)
        XCTAssertTrue(model.showsMenuBarTint)
        XCTAssertTrue(model.showsMenuBarBackground)
        XCTAssertFalse(model.showsInFullScreen)
        model.showsInFullScreen = true
        model.showsMenuBarTint = false
        model.showsMenuBarBackground = true
        model.menuBarOpacityPercent = 50
        let restored = MonitorModel(defaults: defaults)
        XCTAssertFalse(restored.showsMenuBarTint)
        XCTAssertTrue(restored.showsMenuBarBackground)
        XCTAssertEqual(restored.menuBarOpacityPercent, 50)
        XCTAssertTrue(restored.showsInFullScreen)
    }

    @MainActor
    func testLegacyDisabledDisplayStaysDisabledAndInvalidOpacityIsBounded() {
        let defaults = UserDefaults(suiteName: "OtosataTests.Display.\(UUID().uuidString)")!
        defaults.set(false, forKey: "showsMenuBarTint")
        defaults.set(Int.max, forKey: "menuBarOpacityPercent")
        let model = MonitorModel(defaults: defaults)
        XCTAssertFalse(model.showsAnyMenuBarColor)
        XCTAssertEqual(model.menuBarOpacityPercent, 100)
    }

    @MainActor
    func testMonitoringSymbolStaysStableDuringWarnings() {
        XCTAssertEqual(MonitorModel.Status.monitoring.menuSymbol, MonitorModel.Status.warning.menuSymbol)
        XCTAssertEqual(MonitorModel.Status.monitoring.menuText, "監視中")
        XCTAssertEqual(MonitorModel.Status.warning.menuText, "警告")
        XCTAssertEqual(MonitorModel.Status.paused.menuText, "停止")
    }
}
