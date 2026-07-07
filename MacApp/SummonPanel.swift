import AppKit
import SwiftUI

/// A borderless panel must opt in to key status or the spacebar never reaches
/// it. Non-activating, so the app you copied from keeps its windows ordered —
/// only the keyboard focus moves, Spotlight-style.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the summon panel: creation, show/hide with a short fade-and-rise, and
/// the keyboard routing that makes the whole app work — space held is the
/// reading engagement, everything else is a flick. Clicking away or Escape
/// dismisses; position and pause are saved first.
@MainActor
final class SummonPanelController: NSObject, NSWindowDelegate {
    private let panel: KeyablePanel
    private let model: MacReaderViewModel
    private var keyMonitor: Any?

    private static let size = NSSize(width: 680, height: 400)

    init(model: MacReaderViewModel) {
        self.model = model
        panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let host = NSHostingView(rootView: MacReadingView(model: model))
        host.frame = NSRect(origin: .zero, size: Self.size)
        panel.contentView = host
    }

    var isVisible: Bool { panel.isVisible }

    /// Present centered on the screen holding the pointer, in its upper third.
    func show() {
        let screen = NSScreen.screens.first {
            NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
        } ?? NSScreen.main
        guard let screen else { return }

        let frame = screen.visibleFrame
        let origin = NSPoint(
            x: frame.midX - Self.size.width / 2,
            y: frame.minY + frame.height * 0.58 - Self.size.height / 2
        )

        panel.setFrameOrigin(NSPoint(x: origin.x, y: origin.y - 8))
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(
                NSRect(origin: origin, size: Self.size), display: true
            )
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        model.panelWillHide()
        removeKeyMonitor()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.panel.orderOut(nil) }
        })
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Clicking anywhere else is an honest dismissal — same as Escape.
        hide()
    }

    // MARK: - Keys

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private enum Key {
        static let space: UInt16 = 49
        static let escape: UInt16 = 53
        static let enter: UInt16 = 36
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    /// Route one event; returns true when consumed. Space repeats are ignored
    /// (the hold is one engagement, not many), plain keys are swallowed so a
    /// borderless panel never beeps, and ⌘-chords pass through untouched
    /// except ⌘C, which copies the current sentence.
    private func handle(_ event: NSEvent) -> Bool {
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.modifierFlags.contains(.command) {
            if event.type == .keyDown, chars == "c" {
                model.copyCurrentSentence()
                return true
            }
            return false
        }

        switch (event.type, event.keyCode) {
        case (.keyDown, Key.space):
            if !event.isARepeat { model.holdBegan() }
            return true
        case (.keyUp, Key.space):
            model.holdEnded()
            return true
        case (.keyDown, Key.escape):
            hide()
            return true
        case (.keyDown, Key.enter):
            model.enterPressed()
            return true
        case (.keyDown, Key.left):
            model.flickBack()
            return true
        case (.keyDown, Key.right):
            model.flickForward()
            return true
        case (.keyDown, Key.up):
            model.arrowUp()
            return true
        case (.keyDown, Key.down):
            model.arrowDown()
            return true
        case (.keyDown, _):
            switch chars {
            case "t": model.cycleTheme()
            case "c": model.copyCurrentSentence()
            default: break
            }
            return true // Swallow stray plain keys — a calm surface never beeps.
        default:
            return false
        }
    }
}
