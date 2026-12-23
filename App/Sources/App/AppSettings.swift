import Foundation
import Observation

/// Small settings kept in UserDefaults. Journal content and journal-level settings (journals, templates,
/// prompts) are encrypted in the library instead.
@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var showMenuBarItem: Bool { didSet { defaults.set(showMenuBarItem, forKey: "showMenuBarItem") } }
    var lockOnSleep: Bool { didSet { defaults.set(lockOnSleep, forKey: "lockOnSleep") } }
    /// Minutes without activity in Dayleaf before it locks; 0 means never.
    var lockAfterMinutes: Int { didSet { defaults.set(lockAfterMinutes, forKey: "lockAfterMinutes") } }
    var useTouchID: Bool { didSet { defaults.set(useTouchID, forKey: "useTouchID") } }
    var reminderEnabled: Bool { didSet { defaults.set(reminderEnabled, forKey: "reminderEnabled") } }
    var reminderMinutes: Int { didSet { defaults.set(reminderMinutes, forKey: "reminderMinutes") } }
    var quickEntryShortcut: Shortcut { didSet { defaults.set(quickEntryShortcut.storage, forKey: "quickEntryShortcut") } }
    /// Interface and editor text size, 0.85 to 1.6.
    var textScale: Double { didSet { defaults.set(textScale, forKey: "textScale") } }
    var sidebarVisible: Bool { didSet { defaults.set(sidebarVisible, forKey: "sidebarVisible") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "showMenuBarItem": true,
            "lockOnSleep": true,
            "lockAfterMinutes": 15,
            "useTouchID": false,
            "reminderEnabled": false,
            "reminderMinutes": 21 * 60,
            "textScale": 1.0,
            "sidebarVisible": true,
        ])
        showMenuBarItem = defaults.bool(forKey: "showMenuBarItem")
        lockOnSleep = defaults.bool(forKey: "lockOnSleep")
        lockAfterMinutes = defaults.integer(forKey: "lockAfterMinutes")
        useTouchID = defaults.bool(forKey: "useTouchID")
        reminderEnabled = defaults.bool(forKey: "reminderEnabled")
        reminderMinutes = defaults.integer(forKey: "reminderMinutes")
        quickEntryShortcut = Shortcut(storage: defaults.string(forKey: "quickEntryShortcut")) ?? .defaultQuickEntry
        textScale = defaults.double(forKey: "textScale")
        sidebarVisible = defaults.bool(forKey: "sidebarVisible")
    }
}

extension AppSettings {
    func adjustText(by step: Double) {
        textScale = min(1.6, max(0.85, ((textScale + step) * 100).rounded() / 100))
    }
}

/// A global keyboard shortcut: a virtual key code and Carbon modifier flags.
struct Shortcut: Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    var keyLabel: String

    // Carbon modifier bits.
    static let command: UInt32 = 1 << 8
    static let shift: UInt32 = 1 << 9
    static let option: UInt32 = 1 << 11
    static let control: UInt32 = 1 << 12

    /// ⌃⌥⌘J ("J" for journal): unlikely to clash with system or common app shortcuts.
    static let defaultQuickEntry = Shortcut(keyCode: 38, modifiers: control | option | command, keyLabel: "J")

    var symbols: [String] {
        var keys: [String] = []
        if modifiers & Self.control != 0 { keys.append("⌃") }
        if modifiers & Self.option != 0 { keys.append("⌥") }
        if modifiers & Self.shift != 0 { keys.append("⇧") }
        if modifiers & Self.command != 0 { keys.append("⌘") }
        keys.append(keyLabel)
        return keys
    }

    var display: String { symbols.joined() }

    var storage: String { "\(keyCode):\(modifiers):\(keyLabel)" }

    init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    init?(storage: String?) {
        guard let parts = storage?.split(separator: ":", maxSplits: 2), parts.count == 3,
              let code = UInt32(parts[0]), let mods = UInt32(parts[1]) else { return nil }
        self.init(keyCode: code, modifiers: mods, keyLabel: String(parts[2]))
    }
}
