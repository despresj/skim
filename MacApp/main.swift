import AppKit

// Manual bootstrap (no @main): an LSUIElement agent app that manages its own
// panel and status item needs nothing from the storyboard/App-scene machinery.
let delegate = AppDelegate()
let app = NSApplication.shared
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
