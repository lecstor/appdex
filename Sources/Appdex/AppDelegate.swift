import AppKit
import AppdexCore
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = LauncherModel()
    private var panel: LauncherPanel!
    private var keyMonitor: Any?
    private var hotKeys: HotKeyManager!
    private var settings: SettingsController!
    private var watcher: DirectoryWatcher?
    /// With `--background`, an activation that arrives while Appdex is still
    /// launching (e.g. `open` without `-g`) must not open the panel. Anything
    /// after this deadline is the user switching to Appdex, which should.
    /// (A "first activation" latch swallowed the user's first ⌘Tab instead,
    /// because the login agent's `open -g` never activates the app.)
    private var ignoreActivationsUntil: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()

        panel = LauncherPanel(rootView: LauncherView(model: model))
        panel.delegate = self
        model.onLaunch = { [weak self] in self?.hide() }
        model.onOpenSettings = { [weak self] in self?.openSettings() }

        installKeyMonitor()

        // ⌥Space unless changed in Settings (stored as hotKeyCode / hotKeyModifiers).
        hotKeys = HotKeyManager { [weak self] in self?.toggle() }
        settings = SettingsController(hotKeys: hotKeys)

        // Only rescan on file events while visible: auto-updaters write inside
        // bundles constantly, and `show()` rescans on every open anyway.
        watcher = DirectoryWatcher(paths: AppScanner.defaultRoots.map(\.path)) { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.model.rescan()
        }

        // `show()` rescans itself; scanning here too would run two full scans.
        if CommandLine.arguments.contains("--background") {
            ignoreActivationsUntil = Date().addingTimeInterval(2)
            model.rescan()
        } else {
            show()
        }
        #if DEBUG
        writeDebugSnapshotIfRequested()
        #endif
    }

    #if DEBUG
    /// Debug aid: `APPDEX_SNAPSHOT=/path.png [APPDEX_QUERY=term]` renders the
    /// panel to a PNG after a short delay (no screen-recording permission needed).
    private func writeDebugSnapshotIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["APPDEX_SNAPSHOT"] else { return }
        let delay = env["APPDEX_SNAPSHOT_DELAY"].flatMap(Double.init) ?? 1.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            if let query = env["APPDEX_QUERY"] { model.query = query }
            if let moves = env["APPDEX_MOVES"].flatMap(Int.init) {
                (0..<moves).forEach { _ in model.move(.right) }
            }
            // APPDEX_SNAPSHOT_SETTINGS=1 captures the Settings window instead.
            let wantsSettings = env["APPDEX_SNAPSHOT_SETTINGS"] != nil
            if wantsSettings { openSettings() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                // For Settings, capture the frame view so the title bar is included.
                let target = wantsSettings ? NSApp.keyWindow?.contentView?.superview : panel.contentView
                guard let view = target,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                NSLog("Appdex: wrote snapshot to %@", path)
            }
        }
    }
    #endif

    /// Clicking the Dock icon opens the launcher.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A Dock click on an inactive app also fires `applicationDidBecomeActive`;
        // whichever comes second must not show (and rescan) again.
        if !panel.isVisible { show() }
        return false
    }

    /// Switching to Appdex with ⌘Tab should open the launcher, not an empty app.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard panel != nil, !panel.isVisible else { return }
        if let until = ignoreActivationsUntil {
            ignoreActivationsUntil = nil
            if Date() < until { return }
        }
        // A launch-failure alert reactivates Appdex; don't open the panel behind it.
        guard !model.isPresentingAlert, NSApp.modalWindow == nil else { return }
        // Coming back to an open Settings window shouldn't cover it with the launcher.
        guard !settings.isVisible else { return }
        show()
    }

    @objc func openSettings() {
        panel.orderOut(nil)
        settings.show()
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking elsewhere dismisses the launcher, like Spotlight.
        if panel.isVisible && !panel.isKeyWindow && NSApp.modalWindow == nil {
            panel.orderOut(nil)
        }
    }

    // MARK: Show / hide

    func toggle() {
        if panel.isVisible && NSApp.isActive { hide() } else { show() }
    }

    func show() {
        ignoreActivationsUntil = nil
        model.resetForShow()
        model.rescan()
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(
                x: visible.midX - size.width / 2,
                y: visible.midY - size.height / 2 + visible.height * 0.08
            ))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel.orderOut(nil)
        // `NSApp.hide` hides every Appdex window. Leave an open Settings window
        // alone, or ⌘Tab back would find it gone (and open the launcher instead).
        if !settings.isVisible { NSApp.hide(nil) }
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        // While an input method is composing (kana, pinyin, dead-key accents),
        // Return/Esc/arrows/Tab belong to it, not to the launcher.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch Int(event.keyCode) {
        case kVK_Escape:
            if model.query.isEmpty { hide() } else { model.query = "" }
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if flags.contains(.command) { model.revealSelected() } else { model.launchSelected() }
            return true
        // Modified arrows (⇧↑, ⌘←, ...) are text-editing commands: pass through.
        case kVK_UpArrow where flags.isEmpty: model.move(.up); return true
        case kVK_DownArrow where flags.isEmpty: model.move(.down); return true
        // ←/→ walk the grid only while the query is empty; once you've typed,
        // they move the text cursor (↑↓ and Tab still move the selection).
        case kVK_LeftArrow where flags.isEmpty && model.query.isEmpty:
            model.move(.left); return true
        case kVK_RightArrow where flags.isEmpty && model.query.isEmpty:
            model.move(.right); return true
        case kVK_Tab:
            model.move(flags.contains(.shift) ? .left : .right)
            return true
        // Match the character, not the key position, so ⌘R works on any layout.
        case _ where flags == .command && event.charactersIgnoringModifiers?.lowercased() == "r":
            IconCache.shared.clear()
            model.rescan()
            return true
        // The panel takes key events before the menu, so route ⌘, here.
        case _ where flags == .command && event.charactersIgnoringModifiers == ",":
            openSettings()
            return true
        default:
            return false
        }
    }

    // MARK: Menu

    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Show Appdex", action: #selector(showFromMenu), keyEquivalent: "")
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Hide Appdex", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Appdex", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // Standard Edit menu so ⌘A/⌘C/⌘V/⌘Z work in the search field.
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        NSApp.mainMenu = main
    }

    @objc private func showFromMenu() { show() }
}
