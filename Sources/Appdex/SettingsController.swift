import AppKit
import AppdexCore
import Carbon.HIToolbox
import SwiftUI

/// The Settings window: shortcut recorder and "Start at login".
@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private let hotKeys: HotKeyManager
    private var window: NSWindow?
    private var recordMonitor: Any?

    init(hotKeys: HotKeyManager) {
        self.hotKeys = hotKeys
        super.init()
        model.onToggleRecording = { [weak self] in self?.toggleRecording() }
        model.onResetShortcut = { [weak self] in self?.resetShortcut() }
        model.onSetLoginEnabled = { [weak self] in self?.setLoginEnabled($0) }
        model.onOpenLoginItems = { LoginItem.openSystemSettings() }
    }

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        let window = self.window ?? makeWindow()
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Re-reads state that can change outside the app (Login Items approval).
    func refresh() {
        model.shortcutText = KeyNames.display(hotKeys.combo)
        model.shortcutIsDefault = hotKeys.combo == .default
        model.shortcutRegistered = hotKeys.isRegistered
        model.loginState = LoginItem.state
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
        window.title = "Appdex Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        return window
    }

    // MARK: Shortcut recording

    private func toggleRecording() {
        model.isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        model.shortcutError = nil
        model.isRecording = true
        hotKeys.suspend()
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            return self.record(event) ? nil : event
        }
    }

    private func stopRecording() {
        if let recordMonitor { NSEvent.removeMonitor(recordMonitor) }
        recordMonitor = nil
        model.isRecording = false
        hotKeys.resume()
        refresh()
    }

    /// Returns true if the event was consumed by the recorder.
    private func record(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let keyFlags = flags.intersection([.command, .option, .control, .shift])
        if Int(event.keyCode) == kVK_Escape && keyFlags.isEmpty {
            stopRecording()
            return true
        }
        // ⌘W / ⌘Q keep meaning close / quit: stop recording and let them through.
        let character = event.charactersIgnoringModifiers?.lowercased()
        if keyFlags == .command && (character == "w" || character == "q") {
            stopRecording()
            return false
        }
        var modifiers: HotKeyCombo.Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        let combo = HotKeyCombo(keyCode: UInt32(event.keyCode), modifiers: modifiers)

        guard combo.isValid else {
            model.shortcutError = "\(KeyNames.display(combo)) \(HotKeyCombo.requirementDescription). Try again, or press Esc to cancel."
            return true
        }
        // Order matters: `apply` registers the new combo while the old one is
        // suspended; `stopRecording` → `resume()` is then a no-op.
        if hotKeys.apply(combo) {
            model.shortcutError = nil
        } else {
            model.shortcutError = "macOS wouldn't register \(KeyNames.display(combo)). Another app may be using it."
        }
        stopRecording()
        return true
    }

    private func resetShortcut() {
        model.shortcutError = hotKeys.apply(.default)
            ? nil
            : "macOS wouldn't register \(KeyNames.display(.default)). Another app may be using it."
        refresh()
    }

    // MARK: Login item

    private func setLoginEnabled(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            model.loginError = nil
        } catch {
            model.loginError = "Couldn't \(enabled ? "turn on" : "turn off") start at login: \(error.localizedDescription)"
        }
        refresh()
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()  // pick up Login Items changes made in System Settings
    }

    func windowDidResignKey(_ notification: Notification) {
        if model.isRecording { stopRecording() }
    }

    func windowWillClose(_ notification: Notification) {
        if model.isRecording { stopRecording() }
        // Errors describe the last attempt; don't show them stale next time
        // (the login state may have been fixed in System Settings since).
        model.shortcutError = nil
        model.loginError = nil
    }
}
