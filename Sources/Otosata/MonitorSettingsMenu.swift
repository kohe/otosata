import AppKit
import SwiftUI

/// AppKit owns the tracking menu. Live meter updates never replace its items.
struct MonitorSettingsMenu: NSViewRepresentable {
    let model: MonitorModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.isBordered = false
        button.font = .systemFont(ofSize: NSFont.systemFontSize)
        button.menu = context.coordinator.menu
        button.setAccessibilityLabel("設定")
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        // In particular, do not rebuild while NSMenu is tracking a submenu.
    }

    @MainActor
    final class Coordinator: NSObject, NSMenuDelegate {
        let menu = NSMenu()
        private let model: MonitorModel
        private enum Action {
            case mode(SoundDisplayMode)
            case input(String), theme(DisplayTheme), history, background, fullScreen, opacity(Int), preview
            case standardReference, savedReference, measureReference
        }

        init(model: MonitorModel) {
            self.model = model
            super.init()
            menu.autoenablesItems = false
            menu.delegate = self
            addTitle()
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard menu === self.menu else { return }
            // Refresh devices once on opening, never on each audio measurement.
            model.refreshInputDevices()
            menu.removeAllItems()
            addTitle()

            let inputs = submenu("監視するマイク")
            add("システムの標準入力", to: inputs, action: .input(""), checked: model.selectedInputUID.isEmpty)
            for device in model.inputDevices {
                add(device.name, to: inputs, action: .input(device.uid), checked: model.selectedInputUID == device.uid)
            }
            if model.selectedInputMissing {
                add("\(model.selectedInputName)（未接続）", to: inputs,
                    action: .input(model.selectedInputUID), checked: true)
            }
            let themes = submenu("テーマ")
            for theme in DisplayTheme.allCases {
                add(theme.title, to: themes, action: .theme(theme), checked: model.theme == theme)
            }
            let modes = submenu("色の表示方式")
            for mode in SoundDisplayMode.allCases {
                add(mode.title, to: modes, action: .mode(mode), checked: model.soundDisplayMode == mode)
            }
            let reference = submenu("音量の基準")
            add("標準の固定基準", to: reference, action: .standardReference, checked: !model.usesCustomBaseline && !model.isLearningBackground)
            let saved = add("保存した基準", to: reference, action: .savedReference, checked: model.usesCustomBaseline && !model.isLearningBackground)
            saved.isEnabled = model.customBaselineDBFS != nil
            reference.addItem(.separator())
            let measure = add(model.isLearningBackground ? "基準の音量を測定中…" : "この環境で基準を測定（5秒）",
                              to: reference, action: .measureReference)
            measure.isEnabled = model.hasLevel && !model.isLearningBackground && !model.isPreviewingTint
            menu.addItem(.separator())
            add("メニューバーの下に色表示", to: menu, action: .history, checked: model.showsMenuBarTint)
            add("メニューバー全体に色表示", to: menu, action: .background, checked: model.showsMenuBarBackground)
            add("全画面時も表示する", to: menu, action: .fullScreen, checked: model.showsInFullScreen)
            let opacity = submenu("全体の色の濃さ（\(model.menuBarOpacityPercent)%）")
            for percent in stride(from: 10, through: 100, by: 10) {
                add("\(percent)%", to: opacity, action: .opacity(percent), checked: model.menuBarOpacityPercent == percent)
            }
            menu.addItem(.separator())
            let preview = add(model.isPreviewingTint ? "表示テスト中" : "音の変化の表示を試す（12秒）",
                              to: menu, action: .preview)
            preview.isEnabled = model.showsAnyMenuBarColor && !model.isPreviewingTint
        }

        private func addTitle() {
            let title = NSMenuItem(title: "設定", action: nil, keyEquivalent: "")
            title.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            menu.addItem(title)
        }

        private func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let child = NSMenu(title: title)
            child.autoenablesItems = false
            item.submenu = child
            menu.addItem(item)
            return child
        }

        @discardableResult
        private func add(_ title: String, to menu: NSMenu, action: Action, checked: Bool = false) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(selectItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
            item.state = checked ? .on : .off
            menu.addItem(item)
            return item
        }

        @objc private func selectItem(_ item: NSMenuItem) {
            guard let action = item.representedObject as? Action else { return }
            switch action {
            case .mode(let mode): model.soundDisplayMode = mode
            case .input(let uid): model.selectedInputUID = uid
            case .theme(let theme): model.theme = theme
            case .history: model.showsMenuBarTint.toggle()
            case .background: model.showsMenuBarBackground.toggle()
            case .fullScreen: model.showsInFullScreen.toggle()
            case .opacity(let percent): model.menuBarOpacityPercent = percent
            case .preview: model.previewTint()
            case .standardReference: model.useStandardBaseline()
            case .savedReference: model.useSavedBaseline()
            case .measureReference: model.measureBackground()
            }
        }
    }
}
