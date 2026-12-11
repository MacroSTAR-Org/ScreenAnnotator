import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let appState = AppState()
    private var overlayController: OverlayWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMenuBar()
        overlayController = OverlayWindowController(appState: appState)
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: "屏幕批注")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "显示 / 隐藏全部 (⌥A)", action: #selector(toggleHideShow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "切换鼠标穿透", action: #selector(toggleClickThrough), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "定格截图批注 (⌥S)", action: #selector(toggleFreeze), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "清空画布 (⌥C)", action: #selector(clearCanvas), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出屏幕批注", action: #selector(quitApp), keyEquivalent: "q"))

        for item in menu.items {
            item.target = self
        }
        statusItem?.menu = menu
    }

    @objc private func toggleHideShow() {
        overlayController?.toggleHideShow()
    }

    @objc private func toggleClickThrough() {
        overlayController?.toggleClickThrough()
    }

    @objc private func toggleFreeze() {
        appState.onToggleFreeze?()
    }

    @objc private func clearCanvas() {
        appState.clearAll()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
