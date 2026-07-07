import AppKit
import ServiceManagement

/// The agent-app shell: menu-bar presence, the global summon hotkey, the
/// Services-menu entry, and launch-at-login. Everything else lives in the
/// panel.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = MacReaderViewModel()
    private let hotkey = HotkeyManager()
    private var panelController: SummonPanelController?
    private var statusItem: NSStatusItem?
    private var launchAtLoginItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panelController = SummonPanelController(model: model)

        hotkey.onSummon = { [weak self] in self?.toggle() }
        hotkey.register()

        buildStatusItem()
        NSApp.servicesProvider = self
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.panelWillHide()
        hotkey.unregister()
    }

    /// ⌥Space: open on the clipboard, or close if already up — one key both ways.
    private func toggle() {
        guard let panelController else { return }
        if panelController.isVisible {
            panelController.hide()
        } else {
            model.summon()
            panelController.show()
        }
    }

    // MARK: - Status item

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "text.line.first.and.arrowtriangle.forward",
            accessibilityDescription: "Skim"
        )

        let menu = NSMenu()

        let read = NSMenuItem(title: "Read Clipboard", action: #selector(summonFromMenu), keyEquivalent: "")
        read.target = self
        menu.addItem(read)

        menu.addItem(.separator())

        let captures = NSMenuItem(title: "Open Captures File", action: #selector(openCaptures), keyEquivalent: "")
        captures.target = self
        menu.addItem(captures)

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        launchAtLoginItem = login

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Skim", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
    }

    @objc private func summonFromMenu() {
        model.summon()
        panelController?.show()
    }

    @objc private func openCaptures() {
        let url = CaptureFile.url
        if !FileManager.default.fileExists(atPath: url.path) {
            try? "# Skim Captures\n\nSentences flicked out of reads, newest last.\n"
                .write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSSound.beep()
        }
        launchAtLoginItem?.state = service.status == .enabled ? .on : .off
    }

    // MARK: - Services

    /// "Read in Skim" on any selected text, wired via NSServices in Info.plist.
    @objc func readInSkim(
        _ pboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let text = pboard.string(forType: .string) else { return }
        model.importServiceText(text)
        panelController?.show()
    }
}
