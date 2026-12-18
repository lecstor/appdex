import AppdexCore
import Foundation

/// Owns the registered global shortcut and its persisted setting.
@MainActor
final class HotKeyManager {
    private(set) var combo: HotKeyCombo
    private var hotKey: HotKey?
    private let defaults: UserDefaults
    private let action: () -> Void

    init(defaults: UserDefaults = .standard, action: @escaping () -> Void) {
        self.defaults = defaults
        self.action = action
        combo = HotKeyCombo.load(from: defaults)
        hotKey = register(combo)
        if hotKey == nil { NSLog("Appdex: could not register global hotkey") }
    }

    /// False if macOS refused the registration (e.g. another app owns it).
    var isRegistered: Bool { hotKey != nil }

    /// Switches to `newCombo` and saves it. On failure the previous shortcut
    /// is restored and false is returned.
    @discardableResult
    func apply(_ newCombo: HotKeyCombo) -> Bool {
        hotKey = nil  // release the old registration first
        if let registered = register(newCombo) {
            hotKey = registered
            combo = newCombo
            newCombo.save(to: defaults)
            return true
        }
        hotKey = register(combo)
        return false
    }

    /// Temporarily unregisters (while recording a new shortcut, so pressing the
    /// current one is captured instead of toggling the launcher).
    func suspend() { hotKey = nil }

    func resume() {
        if hotKey == nil { hotKey = register(combo) }
    }

    private func register(_ combo: HotKeyCombo) -> HotKey? {
        HotKey(combo: combo) { [weak self] in self?.fire() }
    }

    /// A press can already be queued on the main queue when the hotkey is
    /// suspended (recording started right after it); drop it in that case.
    private func fire() {
        guard hotKey != nil else { return }
        action()
    }
}
