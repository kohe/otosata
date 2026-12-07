import AppKit
import QuartzCore
import OtosataCore

/// A click-through tint above the menu bar. This does not modify system settings
/// or require screen recording/accessibility permissions.
@MainActor
final class MenuBarOverlay {
    private var panels: [TintPanel] = []
    private var visible = false
    private var revision = 0
    private var current = SoundColor()
    private var theme = DisplayTheme.color
    private var showsInFullScreen = false
    private var showsHistory = true
    private var showsBackground = true
    private var backgroundOpacity = 0.3
    private var colorCache = HistoryColorCache()
    private var bandCaches = [HistoryColorCache(), HistoryColorCache(), HistoryColorCache()]
    private var bands: BandTimeline?
    private var history = [SoundColor?](repeating: nil, count: SoundTimeline.capacity)
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var lastPlacementCheck = -Double.infinity

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rebuild() }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPlacement(force: true, reorder: true)
                self?.render(advance: 0)
            }
        }
    }

    func hide() {
        visible = false
        panels.forEach { $0.orderOut(nil) }
    }

    func show(current: SoundColor, history: [SoundColor?], revision: Int, theme: DisplayTheme,
              showsHistory: Bool = true, showsBackground: Bool = true, backgroundOpacity: Double = 0.3, showsInFullScreen: Bool = false, bands: BandTimeline? = nil) {
        let placementChanged = self.showsInFullScreen != showsInFullScreen || (self.bands == nil) != (bands == nil)
        self.bands = bands
        self.showsInFullScreen = showsInFullScreen
        self.theme = theme
        self.showsHistory = showsHistory
        self.showsBackground = showsBackground
        self.backgroundOpacity = backgroundOpacity
        let advance = revision - self.revision
        self.revision = revision
        self.current = current
        self.history = history
        let wasVisible = visible
        visible = true
        if panels.isEmpty {
            rebuild()
        } else {
            refreshPlacement(force: !wasVisible || placementChanged)
        }
        render(advance: wasVisible && (1...3).contains(advance) ? advance : 0)
    }

    private func rebuild() {
        panels.forEach { $0.close() }
        panels.removeAll()
        guard visible else { return }
        for screen in NSScreen.screens {
            // The menu-bar region may be taller on displays with a camera housing.
            let reservedTop = screen.frame.maxY - screen.visibleFrame.maxY
            let height = reservedTop >= 20 && reservedTop <= 64
                ? reservedTop : max(NSStatusBar.system.thickness, screen.safeAreaInsets.top)
            let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - height,
                               width: screen.frame.width, height: height)
            let panel = TintPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
            panel.displayFrame = screen.frame
            panel.title = "Otosata メニューバーの色"
            // Full-screen app content can sit above the status-bar level. This
            // remains nonactivating and click-through, including across Spaces.
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications,
                                        .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.ignoresMouseEvents = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = TintView(frame: NSRect(origin: .zero, size: frame.size))
            panels.append(panel)
        }
        refreshPlacement(force: true)
        render(advance: 0)
    }

    private func refreshPlacement(force: Bool = false, reorder: Bool = false) {
        guard visible else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // Reuse the existing audio/display updates; never add a polling timer.
        guard force || now - lastPlacementCheck >= 0.25 else { return }
        lastPlacementCheck = now
        let menuWindows = MenuBarPlacement.visibleMenuWindows()
        let desktopTop = NSScreen.screens.first?.frame.maxY ?? 0
        for panel in panels {
            let menuFrame = MenuBarPlacement.frame(screen: panel.displayFrame, desktopTop: desktopTop, menuWindows: menuWindows)
            panel.isCompactStrip = menuFrame == nil
            if var frame = MenuBarPlacement.frame(screen: panel.displayFrame, desktopTop: desktopTop, menuWindows: menuWindows,
                                                 showsInFullScreen: showsInFullScreen) {
                if panel.isCompactStrip, bands != nil, showsHistory {
                    frame.origin.y = panel.displayFrame.maxY - 9
                    frame.size.height = 9
                }
                if panel.frame != frame { panel.setFrame(frame, display: false) }
                // Rejoin the active Space on a Space change, never on every audio update.
                if reorder || !panel.isVisible { panel.orderFrontRegardless() }
            } else if panel.isVisible {
                panel.orderOut(nil)
            }
        }
    }

    private func render(advance: Int) {
        guard panels.contains(where: { $0.isVisible }) else { return }
        var rows: [[CGColor]] = []
        if showsHistory {
            if let bands {
                let timelines = [bands.low, bands.mid, bands.high]
                rows = timelines.indices.map { index in
                    bandCaches[index].colors(for: timelines[index].history, revision: timelines[index].revision, theme: theme)
                }
            } else {
                rows = [colorCache.colors(for: history, revision: revision, theme: theme)]
            }
        }
        for panel in panels where panel.isVisible {
            (panel.contentView as? TintView)?.update(
                color: panel.isCompactStrip
                    ? (showsHistory ? .clear : theme.historyColor(for: current))
                    : (showsBackground ? theme.backgroundColor(for: current, opacity: backgroundOpacity) : .clear),
                rows: rows, advance: advance
            )
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
    }
}

private final class TintPanel: NSPanel {
    var displayFrame = NSRect.zero
    var isCompactStrip = false
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Allow placement in the menu-bar region rather than AppKit's usable area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class TintView: NSView {
    private let tint = CALayer()
    private let strips = [CAGradientLayer(), CAGradientLayer(), CAGradientLayer()]
    private let historyTrack = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(tint)
        layer?.addSublayer(historyTrack)
        for strip in strips {
            layer?.addSublayer(strip)
            strip.startPoint = CGPoint(x: 0, y: 0.5)
            strip.endPoint = CGPoint(x: 1, y: 0.5)
        }
        historyTrack.backgroundColor = NSColor.gray.withAlphaComponent(0.08).cgColor
    }

    required init?(coder: NSCoder) { nil }

    func update(color: NSColor, rows: [[CGColor]], advance: Int) {
        let step = bounds.width / CGFloat(max(1, (rows.first?.count ?? 0) - 1))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        historyTrack.isHidden = rows.isEmpty
        tint.frame = bounds
        historyTrack.frame = CGRect(x: 0, y: 0, width: bounds.width, height: rows.count == 3 ? 9 : 5)
        for (index, strip) in strips.enumerated() {
            strip.isHidden = index >= rows.count
            guard index < rows.count else { strip.removeAllAnimations(); continue }
            let history = rows[index]
            let height: CGFloat = rows.count == 3 ? 3 : 5
            strip.frame = CGRect(x: -3 * step, y: CGFloat(index) * height,
                                 width: bounds.width + 3 * step, height: height)
            strip.colors = Array(repeating: history.first ?? NSColor.clear.cgColor, count: 3) + history
            if advance > 0 {
                let movement = CABasicAnimation(keyPath: "transform.translation.x")
                movement.fromValue = step * CGFloat(advance)
                movement.toValue = 0
                movement.duration = SoundTimeline.interval
                movement.timingFunction = CAMediaTimingFunction(name: .linear)
                strip.add(movement, forKey: "scroll")
            } else { strip.removeAnimation(forKey: "scroll") }
        }
        let previous = (tint.presentation() ?? tint).backgroundColor
        tint.backgroundColor = color.cgColor
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "backgroundColor")
        fade.fromValue = previous
        fade.toValue = color.cgColor
        fade.duration = 0.2
        tint.add(fade, forKey: "color")
    }
}
