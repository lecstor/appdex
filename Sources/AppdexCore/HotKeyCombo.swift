import Foundation

/// A global keyboard shortcut: a virtual key code plus modifiers.
///
/// Stored in UserDefaults as the Carbon key code and Carbon modifier mask
/// (`hotKeyCode` / `hotKeyModifiers`), which is what `RegisterEventHotKey`
/// takes.
public struct HotKeyCombo: Equatable, Sendable {
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        // Carbon masks (Carbon.HIToolbox `cmdKey`, `shiftKey`, ...).
        static let carbonCommand: UInt32 = 1 << 8
        static let carbonShift: UInt32 = 1 << 9
        static let carbonOption: UInt32 = 1 << 11
        static let carbonControl: UInt32 = 1 << 12

        public var carbonFlags: UInt32 {
            var flags: UInt32 = 0
            if contains(.command) { flags |= Self.carbonCommand }
            if contains(.shift) { flags |= Self.carbonShift }
            if contains(.option) { flags |= Self.carbonOption }
            if contains(.control) { flags |= Self.carbonControl }
            return flags
        }

        public init(carbonFlags: UInt32) {
            var mods: Modifiers = []
            if carbonFlags & Self.carbonCommand != 0 { mods.insert(.command) }
            if carbonFlags & Self.carbonShift != 0 { mods.insert(.shift) }
            if carbonFlags & Self.carbonOption != 0 { mods.insert(.option) }
            if carbonFlags & Self.carbonControl != 0 { mods.insert(.control) }
            self = mods
        }

        /// Symbols in Apple's canonical order: ⌃⌥⇧⌘.
        public var symbols: String {
            var s = ""
            if contains(.control) { s += "⌃" }
            if contains(.option) { s += "⌥" }
            if contains(.shift) { s += "⇧" }
            if contains(.command) { s += "⌘" }
            return s
        }
    }

    public static let defaultsKeyCode = "hotKeyCode"
    public static let defaultsModifiers = "hotKeyModifiers"

    /// ⌥Space. (kVK_Space == 49.)
    public static let `default` = HotKeyCombo(keyCode: 49, modifiers: .option)

    public let keyCode: UInt32
    public let modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// F1–F20 may be used on their own. Anything else needs ⌥ or ⌃.
    ///
    /// ⌘ alone (or ⌘⇧) isn't enough: a global hotkey beats every app's menu
    /// shortcuts, so ⌘C / ⌘W / ⌘Q would stop copying, closing and quitting
    /// everywhere. ⇧ alone would swallow ordinary typing.
    public var isValid: Bool {
        if Self.functionKeyCodes.contains(keyCode) { return true }
        return !modifiers.intersection([.option, .control]).isEmpty
    }

    /// What's missing for an invalid combo, for the Settings window.
    public static let requirementDescription = "needs ⌥ or ⌃ (F-keys can be used on their own)"

    /// e.g. "⌥Space", "⌃⌘K".
    public func displayString(keyName: String) -> String {
        modifiers.symbols + keyName
    }

    // MARK: Persistence

    public static func load(from defaults: UserDefaults) -> HotKeyCombo {
        guard let code = (defaults.object(forKey: defaultsKeyCode) as? Int).flatMap({ UInt32(exactly: $0) }),
              let mods = (defaults.object(forKey: defaultsModifiers) as? Int).flatMap({ UInt32(exactly: $0) }),
              // Virtual key codes are 16-bit (UCKeyTranslate takes a UInt16).
              code <= UInt32(UInt16.max)
        else { return .default }
        let combo = HotKeyCombo(keyCode: code, modifiers: Modifiers(carbonFlags: mods))
        return combo.isValid ? combo : .default
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(Int(keyCode), forKey: Self.defaultsKeyCode)
        defaults.set(Int(modifiers.carbonFlags), forKey: Self.defaultsModifiers)
    }

    // kVK_F1 ... kVK_F20
    static let functionKeyCodes: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
        105, 107, 113, 106, 64, 79, 80, 90,
    ]
}
