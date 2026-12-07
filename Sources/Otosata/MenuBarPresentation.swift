import Combine
import SwiftUI

/// Owns the monitor without forwarding its 10 Hz measurements to the App scene.
@MainActor
final class MonitorSession: ObservableObject {
    let monitor: MonitorModel
    let presentation: MenuBarPresentation

    init() {
        let monitor = MonitorModel()
        self.monitor = monitor
        presentation = MenuBarPresentation(model: monitor)
    }
}

/// Only meaningful menu/status changes may rebuild the menu bar and commands.
@MainActor
final class MenuBarPresentation: ObservableObject {
    struct Value: Equatable {
        var status: MonitorModel.Status
        var canPreview: Bool
    }

    @Published private(set) var value: Value
    private var subscription: AnyCancellable?

    init(model: MonitorModel) {
        value = Value(status: model.status, canPreview: model.showsAnyMenuBarColor && !model.isPreviewingTint)
        subscription = Publishers.CombineLatest4(model.$status, model.$showsMenuBarTint, model.$showsMenuBarBackground, model.$isPreviewingTint)
            .map { Value(status: $0, canPreview: ($1 || $2) && !$3) }
            .removeDuplicates()
            .sink { [weak self] value in
                guard self?.value != value else { return }
                self?.value = value
            }
    }
}

struct MonitorMenuLabel: View {
    @ObservedObject var presentation: MenuBarPresentation

    // MenuBarExtra uses the NSImage's intrinsic size for the status item.
    private static let menuIcon: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let source = NSApplication.shared.applicationIconImage!
        return NSImage(size: size, flipped: false) { bounds in
            source.draw(in: bounds)
            return true
        }
    }()

    var body: some View {
        let status = presentation.value.status
        Label {
            Text(status.menuText)
        } icon: {
            Image(nsImage: Self.menuIcon)
                .renderingMode(.original)
        }
        .accessibilityLabel("Otosata、\(status.title)")
        .help("Otosata：\(status.title)。クリックして音量や設定を確認")
    }
}

struct SoundDisplayCommands: Commands {
    let model: MonitorModel
    @ObservedObject var presentation: MenuBarPresentation

    var body: some Commands {
        CommandMenu("音の表示") {
            Button("音の変化の表示を試す") { model.previewTint() }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!presentation.value.canPreview)
        }
    }
}

/// The cached, closed popover must not keep observing live audio measurements.
struct MonitorPopover: View {
    let model: MonitorModel
    @State private var isVisible = false

    var body: some View {
        ZStack {
            if isVisible {
                MonitorView(model: model)
            } else {
                Color.clear.frame(width: 380, height: 1)
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }
}
