import CoreGraphics
import Foundation

enum MenuBarPlacement {
    /// Geometry only: no window titles, screenshots, or screen-recording access.
    static func visibleMenuWindows() -> [CGRect] {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == menuLevel,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any] else { return nil }
            return CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
    }

    /// Core Graphics uses a top-left origin; AppKit uses a bottom-left origin.
    /// Hidden menus have no overlay unless the full-screen strip is explicitly enabled.
    static func frame(screen: CGRect, desktopTop: CGFloat, menuWindows: [CGRect],
                      showsInFullScreen: Bool = false) -> CGRect? {
        let top = desktopTop - screen.maxY
        let heights = menuWindows.compactMap { menu -> CGFloat? in
            guard !menu.isNull, !menu.isInfinite,
                  menu.width >= 80, menu.height > 0, menu.height <= 64,
                  menu.minX >= screen.minX - 1, menu.minX <= screen.minX + 32,
                  menu.maxX > screen.minX + 64,
                  menu.minY >= top - menu.height, menu.minY <= top + 8,
                  menu.maxY > top else { return nil }
            return min(64, menu.maxY - top)
        }
        guard let height = heights.max(), height > 0 else {
            guard showsInFullScreen else { return nil }
            return CGRect(x: screen.minX, y: screen.maxY - 5, width: screen.width, height: 5)
        }
        return CGRect(x: screen.minX, y: screen.maxY - height, width: screen.width, height: height)
    }
}
