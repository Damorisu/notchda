import AppKit

final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppState
    private let settingsWindow: SettingsWindowController
    private let statusItem: NSStatusItem

    init(
        model: AppState,
        settingsWindow: SettingsWindowController
    ) {
        self.model = model
        self.settingsWindow = settingsWindow
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        let image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Notchda")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "Notchda"

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        rebuildMenu(menu)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item(
            model.presentation == .expanded ? "아일랜드 닫기" : "아일랜드 열기",
            action: #selector(toggleIsland),
            key: "n"
        ))
        menu.addItem(.separator())

        menu.addItem(item("지금 재생 중", action: #selector(showMedia), key: "m"))
        menu.addItem(item("복사 기록", action: #selector(showClipboard), key: "v"))
        menu.addItem(.separator())
        menu.addItem(item("설정…", action: #selector(showSettings), key: ","))
        menu.addItem(item("Notchda 종료", action: #selector(quit), key: "q"))
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func toggleIsland() { model.toggleExpanded() }
    @objc private func showMedia() { model.openMedia() }
    @objc private func showClipboard() { model.openClipboardHistory() }
    @objc private func showSettings() { settingsWindow.present() }
    @objc private func quit() { NSApp.terminate(nil) }
}
