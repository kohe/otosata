import CoreGraphics
import XCTest
@testable import Otosata

final class MenuBarPlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1200)

    func testVisibleMenuBarUsesOnlyTheMenuRegion() {
        let menu = CGRect(x: 0, y: 0, width: 1920, height: 30)
        XCTAssertEqual(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [menu]),
                       CGRect(x: 0, y: 1170, width: 1920, height: 30))
    }

    func testHiddenMenuBarDoesNotFallBackToTheTopOfTheFullscreenApp() {
        XCTAssertNil(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: []))
        let hiddenMenu = CGRect(x: 0, y: -30, width: 1920, height: 30)
        XCTAssertNil(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [hiddenMenu]))
    }

    func testOptInShowsStripWithoutRelyingOnTheActiveAppsFullScreenFlag() {
        XCTAssertEqual(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [],
                                              showsInFullScreen: true),
                       CGRect(x: 0, y: 1195, width: 1920, height: 5))
        XCTAssertNil(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [],
                                            showsInFullScreen: false))
        let secondary = CGRect(x: -1440, y: 100, width: 1440, height: 900)
        XCTAssertEqual(MenuBarPlacement.frame(screen: secondary, desktopTop: 1200, menuWindows: [],
                                              showsInFullScreen: true),
                       CGRect(x: -1440, y: 995, width: 1440, height: 5))
    }

    func testVisibleMenuTakesPriorityOverFullScreenStrip() {
        let menu = CGRect(x: 0, y: 0, width: 1920, height: 30)
        XCTAssertEqual(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [menu],
                                              showsInFullScreen: true),
                       CGRect(x: 0, y: 1170, width: 1920, height: 30))
    }

    func testRevealingMenuBarOnlyUsesTheVisiblePart() {
        let slidingMenu = CGRect(x: 0, y: -20, width: 1920, height: 30)
        XCTAssertEqual(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [slidingMenu]),
                       CGRect(x: 0, y: 1190, width: 1920, height: 10))
    }

    func testSecondaryDisplayUsesItsOwnMenuBar() {
        let secondary = CGRect(x: -1440, y: 100, width: 1440, height: 900)
        let primaryMenu = CGRect(x: 0, y: 0, width: 1920, height: 30)
        let secondaryMenu = CGRect(x: -1440, y: 200, width: 1440, height: 24)
        XCTAssertEqual(MenuBarPlacement.frame(screen: secondary, desktopTop: 1200, menuWindows: [primaryMenu, secondaryMenu]),
                       CGRect(x: -1440, y: 976, width: 1440, height: 24))
        XCTAssertNil(MenuBarPlacement.frame(screen: secondary, desktopTop: 1200, menuWindows: [primaryMenu]))
    }

    func testFloatingMenuWorksButAppToolbarsAndFullscreenWindowsDoNot() {
        XCTAssertNotNil(MenuBarPlacement.frame(screen: screen, desktopTop: 1200,
                                               menuWindows: [CGRect(x: 8, y: 4, width: 600, height: 26)]))
        for window in [CGRect(x: 0, y: 30, width: 1920, height: 30),
                       CGRect(x: 0, y: 0, width: 1920, height: 1200)] {
            XCTAssertNil(MenuBarPlacement.frame(screen: screen, desktopTop: 1200, menuWindows: [window]))
        }
    }
}
