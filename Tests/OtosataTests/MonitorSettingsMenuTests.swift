import AppKit
import XCTest
@testable import Otosata

final class MonitorSettingsMenuTests: XCTestCase {
    @MainActor
    func testBandModeCanBeSelectedAndPersistsWithoutStartingMicrophone() {
        let suite = "OtosataTests.BandMode.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        XCTAssertEqual(model.soundDisplayMode, .frequency)
        let coordinator = MonitorSettingsMenu.Coordinator(model: model)
        coordinator.menuNeedsUpdate(coordinator.menu)
        let modes = coordinator.menu.items.first { $0.title == "色の表示方式" }!.submenu!
        let bands = modes.items.first { $0.title == SoundDisplayMode.bands.title }!
        XCTAssertTrue(NSApplication.shared.sendAction(bands.action!, to: bands.target, from: bands))
        XCTAssertEqual(model.soundDisplayMode, .bands)
        XCTAssertEqual(MonitorModel(defaults: defaults).soundDisplayMode, .bands)
        XCTAssertFalse(model.wantsMonitoring)
        coordinator.menuNeedsUpdate(coordinator.menu)
        let refreshed = coordinator.menu.items.first { $0.title == "色の表示方式" }!.submenu!
        XCTAssertEqual(refreshed.items.last?.state, .on)
    }

    @MainActor
    func testReferenceMeasurementIsAnOptionalMenuActionRequiringMonitoring() {
        let defaults = UserDefaults(suiteName: "OtosataTests.NativeMenu.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        let coordinator = MonitorSettingsMenu.Coordinator(model: model)
        coordinator.menuNeedsUpdate(coordinator.menu)
        let reference = coordinator.menu.items.first { $0.title == "音量の基準" }!.submenu!
        XCTAssertEqual(reference.items.first { $0.title == "標準の固定基準" }?.state, .on)
        XCTAssertEqual(reference.items.first { $0.title == "保存した基準" }?.isEnabled, false)
        XCTAssertEqual(reference.items.first { $0.title == "この環境で基準を測定（5秒）" }?.isEnabled, false)
    }

    @MainActor
    func testMeasurementUpdatesKeepNativeMenuItemsAndSubmenusAlive() {
        let defaults = UserDefaults(suiteName: "OtosataTests.NativeMenu.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        let coordinator = MonitorSettingsMenu.Coordinator(model: model)
        coordinator.menuNeedsUpdate(coordinator.menu)
        let originalItems = coordinator.menu.items
        let originalThemes = originalItems.first { $0.title == "テーマ" }!.submenu!
        let originalChoices = originalThemes.items
        for _ in 0..<100 {
            model.measureBackground()
            model.objectWillChange.send()
        }
        XCTAssertEqual(coordinator.menu.items.count, originalItems.count)
        for (before, after) in zip(originalItems, coordinator.menu.items) {
            XCTAssertTrue(before === after)
        }
        for (before, after) in zip(originalChoices, originalThemes.items) {
            XCTAssertTrue(before === after)
        }
    }

    @MainActor
    func testFullScreenOptionCanBeToggledFromTheMenu() {
        let defaults = UserDefaults(suiteName: "OtosataTests.FullScreenMenu.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        let coordinator = MonitorSettingsMenu.Coordinator(model: model)
        for expected in [false, true, false] {
            coordinator.menuNeedsUpdate(coordinator.menu)
            let item = coordinator.menu.items.first { $0.title == "全画面時も表示する" }!
            XCTAssertEqual(item.state, expected ? .on : .off)
            XCTAssertEqual(model.showsInFullScreen, expected)
            XCTAssertTrue(NSApplication.shared.sendAction(item.action!, to: item.target, from: item))
        }
    }

    @MainActor
    func testSettingsAreRefreshedOnTheNextOpeningOnly() {
        let defaults = UserDefaults(suiteName: "OtosataTests.NativeMenu.\(UUID().uuidString)")!
        let model = MonitorModel(defaults: defaults)
        let coordinator = MonitorSettingsMenu.Coordinator(model: model)
        coordinator.menuNeedsUpdate(coordinator.menu)
        model.menuBarOpacityPercent = 60
        XCTAssertNotNil(coordinator.menu.items.first { $0.title == "全体の色の濃さ（30%）" })
        coordinator.menuNeedsUpdate(coordinator.menu)
        let opacity = coordinator.menu.items.first { $0.title == "全体の色の濃さ（60%）" }!.submenu!
        XCTAssertEqual(opacity.items.first { $0.title == "60%" }?.state, .on)
        XCTAssertEqual(opacity.items.first { $0.title == "30%" }?.state, .off)
    }
}
