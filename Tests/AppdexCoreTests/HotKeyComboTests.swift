import Foundation
import Testing
@testable import AppdexCore

@Suite struct HotKeyComboTests {
    @Test func carbonFlagsRoundTrip() {
        let all: HotKeyCombo.Modifiers = [.command, .option, .control, .shift]
        #expect(all.carbonFlags == 256 | 512 | 2048 | 4096)
        #expect(HotKeyCombo.Modifiers(carbonFlags: all.carbonFlags) == all)
        #expect(HotKeyCombo.Modifiers(carbonFlags: 2048) == .option)
    }

    @Test func symbolsUseAppleOrder() {
        let mods: HotKeyCombo.Modifiers = [.command, .shift, .option, .control]
        #expect(mods.symbols == "⌃⌥⇧⌘")
        #expect(HotKeyCombo.default.displayString(keyName: "Space") == "⌥Space")
    }

    @Test func validity() {
        #expect(HotKeyCombo(keyCode: 49, modifiers: .option).isValid)
        #expect(HotKeyCombo(keyCode: 40, modifiers: [.control, .command]).isValid)
        #expect(HotKeyCombo(keyCode: 49, modifiers: [.option, .command]).isValid)
        // Plain letters, or ⇧+letter, would swallow ordinary typing.
        #expect(!HotKeyCombo(keyCode: 40, modifiers: []).isValid)
        #expect(!HotKeyCombo(keyCode: 40, modifiers: .shift).isValid)
        // ⌘ / ⌘⇧ + key would steal every app's menu shortcut (⌘C = 8, ⌘W = 13, ⌘Q = 12).
        #expect(!HotKeyCombo(keyCode: 8, modifiers: .command).isValid)
        #expect(!HotKeyCombo(keyCode: 13, modifiers: .command).isValid)
        #expect(!HotKeyCombo(keyCode: 12, modifiers: [.command, .shift]).isValid)
        #expect(!HotKeyCombo(keyCode: 49, modifiers: .command).isValid)
        // Function keys may stand alone (F5 = 96).
        #expect(HotKeyCombo(keyCode: 96, modifiers: []).isValid)
    }

    @Test func persistence() throws {
        let suite = "appdex-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(HotKeyCombo.load(from: defaults) == .default)

        let combo = HotKeyCombo(keyCode: 40, modifiers: [.control, .command])
        combo.save(to: defaults)
        #expect(defaults.integer(forKey: "hotKeyModifiers") == 256 | 4096)
        #expect(HotKeyCombo.load(from: defaults) == combo)
    }

    @Test func invalidStoredValuesFallBackToDefault() throws {
        let suite = "appdex-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(-1, forKey: "hotKeyCode")
        defaults.set(2048, forKey: "hotKeyModifiers")
        #expect(HotKeyCombo.load(from: defaults) == .default)

        // Key codes beyond 16 bits used to crash Settings (UInt16 conversion).
        defaults.set(70_000, forKey: "hotKeyCode")
        defaults.set(2048, forKey: "hotKeyModifiers")
        #expect(HotKeyCombo.load(from: defaults) == .default)

        // A stored shortcut with no real modifier is rejected too.
        defaults.set(40, forKey: "hotKeyCode")
        defaults.set(0, forKey: "hotKeyModifiers")
        #expect(HotKeyCombo.load(from: defaults) == .default)
    }
}
