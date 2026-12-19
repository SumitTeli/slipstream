import Foundation

// Adapted from Freefall (MIT License, Copyright (c) 2026 Freefall contributors): Shortcut, ShortcutRules and SystemShortcuts
// (app/Sources/FreefallCore/Shortcuts.swift). See THIRD_PARTY.md.

/// One key plus modifiers, such as Control-Option-Space.
public struct Chord: Hashable, Sendable {
    public enum Modifier: String, CaseIterable, Comparable, Sendable {
        case control, option, shift, cmd
        public var symbol: String { self == .control ? "\u{2303}" : self == .option ? "\u{2325}" : self == .shift ? "\u{21E7}" : "\u{2318}" }
        /// The bits Carbon's RegisterEventHotKey takes.
        public var carbon: UInt32 { self == .cmd ? 0x0100 : self == .shift ? 0x0200 : self == .option ? 0x0800 : 0x1000 }
        public static func < (a: Modifier, b: Modifier) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
    }
    public var keyCode: UInt16
    public var modifiers: Set<Modifier>
    public init(keyCode: UInt16, modifiers: Set<Modifier>) { self.keyCode = keyCode; self.modifiers = modifiers }

    public var carbonModifiers: UInt32 { modifiers.reduce(0) { $0 | $1.carbon } }
    /// From NSEvent modifier bits.
    public static func modifiers(fromFlags raw: UInt64) -> Set<Modifier> {
        var m = Set<Modifier>()
        if raw & 0x0004_0000 != 0 { m.insert(.control) }
        if raw & 0x0008_0000 != 0 { m.insert(.option) }
        if raw & 0x0002_0000 != 0 { m.insert(.shift) }
        if raw & 0x0010_0000 != 0 { m.insert(.cmd) }
        return m
    }
    public var display: String { modifiers.sorted().map(\.symbol).joined() + Self.keyName(keyCode) }
    /// For VoiceOver and sentences: "Control, Option and Space".
    public var words: String {
        let names = modifiers.sorted().map { $0 == .cmd ? "Command" : $0.rawValue.capitalized } + [Self.keyName(keyCode)]
        return names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
    private static let named: [UInt16: String] = [
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Esc", 117: "Fwd Delete", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
        123: "\u{2190}", 124: "\u{2192}", 125: "\u{2193}", 126: "\u{2191}",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    /// US key positions, which is how macOS names them in shortcuts.
    private static let letters: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 50: "`",
    ]
    public static func keyName(_ code: UInt16) -> String { named[code] ?? letters[code] ?? "Key \(code)" }
    static let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
    public var isFunctionKey: Bool { Self.functionKeys.contains(keyCode) }
    public static let escape: UInt16 = 53

    /// How it is saved: "49:control,option".
    public var stored: String { "\(keyCode):" + modifiers.sorted().map(\.rawValue).joined(separator: ",") }
    public init?(stored s: String) {
        let p = s.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard p.count == 2, let code = UInt16(p[0]) else { return nil }
        var mods = Set<Modifier>()
        for m in p[1].split(separator: ",") { guard let x = Modifier(rawValue: String(m)) else { return nil }; mods.insert(x) }
        self.init(keyCode: code, modifiers: mods)
    }
    /// The backup shortcut people have always had.
    public static let defaultBackup = Chord(keyCode: 49, modifiers: [.control, .option])
}

public struct ShortcutConflict: Equatable, Sendable {
    public var message: String
    /// A blocking one is refused; the other is shown and the choice is kept.
    public var blocking: Bool
}

/// Which shortcuts are safe to use. Soft conflicts name only what macOS does on this Mac.
public enum ShortcutRules {
    private struct Known { var chord: Chord; var name: String; var soft = false }
    private static func k(_ code: UInt16, _ m: Set<Chord.Modifier>, _ name: String, soft: Bool = false) -> Known { Known(chord: Chord(keyCode: code, modifiers: m), name: name, soft: soft) }
    private static let known: [Known] = [
        k(49, [.cmd], "Spotlight"), k(49, [.option, .cmd], "Finder search"), k(49, [.control, .cmd], "Emoji & Symbols"),
        k(48, [.cmd], "the app switcher"), k(48, [.shift, .cmd], "the app switcher"), k(50, [.cmd], "switching windows"),
        k(12, [.cmd], "Quit"), k(12, [.shift, .cmd], "Log Out"), k(12, [.control, .cmd], "Lock Screen"), k(53, [.option, .cmd], "Force Quit"),
        k(13, [.cmd], "Close Window"), k(4, [.cmd], "Hide"), k(4, [.option, .cmd], "Hide Others"), k(46, [.cmd], "Minimize"), k(43, [.cmd], "Settings in every app"),
        k(3, [.control, .cmd], "Full Screen"), k(8, [.cmd], "Copy"), k(9, [.cmd], "Paste"), k(7, [.cmd], "Cut"), k(6, [.cmd], "Undo"), k(6, [.shift, .cmd], "Redo"),
        k(0, [.cmd], "Select All"), k(1, [.cmd], "Save"), k(35, [.cmd], "Print"), k(45, [.cmd], "New"), k(31, [.cmd], "Open"), k(3, [.cmd], "Find"), k(17, [.cmd], "New Tab"),
        k(20, [.shift, .cmd], "Screenshot"), k(21, [.shift, .cmd], "Screenshot"), k(23, [.shift, .cmd], "Screenshot"), k(44, [.shift, .cmd], "Help"),
        k(126, [.control], "Mission Control"), k(125, [.control], "App Expos\u{e9}"), k(123, [.control], "switching Spaces"), k(124, [.control], "switching Spaces"),
        k(49, [.control], "switching the keyboard input source", soft: true), k(49, [.control, .option], "switching the keyboard input source", soft: true),
    ]
    private static let table: [Chord: Known] = Dictionary(known.map { ($0.chord, $0) }, uniquingKeysWith: { a, _ in a })

    /// Nil when `c` is fine. `others` are the other Slipstream shortcuts. `inputSourceHeld`: macOS switches the keyboard source on Control-Space on this Mac.
    public static func conflict(_ c: Chord, others: [Chord] = [], inputSourceHeld: Bool = false) -> ShortcutConflict? {
        if c.keyCode == Chord.escape { return ShortcutConflict(message: "Esc is kept for stopping.", blocking: true) }
        if others.contains(c) { return ShortcutConflict(message: "\(c.display) is already used by Slipstream. Each shortcut needs its own keys.", blocking: true) }
        if c.modifiers.subtracting([.shift]).isEmpty, !c.isFunctionKey {
            return ShortcutConflict(message: "Add \u{2303}, \u{2325} or \u{2318}, so normal typing never starts it.", blocking: true)
        }
        if let known = table[c] {
            if known.soft { return inputSourceHeld ? ShortcutConflict(message: "\(c.display) also switches the keyboard input source on this Mac. Pick another.", blocking: false) : nil }
            return ShortcutConflict(message: "\(c.display) is used by macOS for \(known.name).", blocking: true)
        }
        return nil
    }
}

/// What macOS itself holds on this Mac. With more than one keyboard, it switches the input source on Control-Space and Control-Option-Space.
/// Pure: the caller reads the two preference values.
public enum SystemShortcuts {
    /// The enabled input-source shortcuts from `AppleSymbolicHotKeys` (60 = previous source, 61 = next). A Mac that never changed them has no entry: the defaults apply.
    public static func inputSourceShortcuts(symbolicHotKeys: [String: Any]?) -> [Chord] {
        let defaults: [(id: String, chord: Chord)] = [("60", Chord(keyCode: 49, modifiers: [.control])), ("61", Chord(keyCode: 49, modifiers: [.control, .option]))]
        var out: [Chord] = []
        for d in defaults {
            guard let entry = symbolicHotKeys?[d.id] as? [String: Any] else { out.append(d.chord); continue }
            guard (entry["enabled"] as? NSNumber)?.boolValue ?? false else { continue }
            let p = ((entry["value"] as? [String: Any])?["parameters"] as? [NSNumber]) ?? []
            guard p.count >= 3, let key = UInt16(exactly: p[1].intValue) else { out.append(d.chord); continue }
            out.append(Chord(keyCode: key, modifiers: Chord.modifiers(fromFlags: p[2].uint64Value)))
        }
        return out
    }
    /// Keyboard layouts and input methods; the emoji palette and press-and-hold do not count.
    public static func keyboardSources(_ enabled: [[String: Any]]?) -> Int {
        (enabled ?? []).filter { ($0["InputSourceKind"] as? String) != "Non Keyboard Input Method" }.count
    }
    public static func holds(_ c: Chord, symbolicHotKeys: [String: Any]?, keyboardSources: Int) -> Bool {
        keyboardSources > 1 && inputSourceShortcuts(symbolicHotKeys: symbolicHotKeys).contains(c)
    }
}

/// The key held to talk. Anything else is the user's choice from Settings; the default is what the app always did.
public enum TalkKey: Equatable, Sendable {
    case anyRight, rightOption, rightCommand, rightControl, fn, chord(Chord)

    public static let standard = TalkKey.anyRight
    public static let all: [TalkKey] = [.anyRight, .rightOption, .rightCommand, .rightControl, .fn]

    public var stored: String {
        switch self {
        case .anyRight: return "any"
        case .rightOption: return "rightOption"
        case .rightCommand: return "rightCommand"
        case .rightControl: return "rightControl"
        case .fn: return "fn"
        case .chord(let c): return "chord:" + c.stored
        }
    }
    /// Anything unreadable means the default, so a damaged setting never leaves the Mac without a talk key.
    public init(stored s: String?) {
        switch s {
        case "rightOption": self = .rightOption
        case "rightCommand": self = .rightCommand
        case "rightControl": self = .rightControl
        case "fn": self = .fn
        case let s? where s.hasPrefix("chord:"):
            if let c = Chord(stored: String(s.dropFirst(6))), ShortcutRules.conflict(c)?.blocking != true { self = .chord(c) } else { self = .anyRight }
        default: self = .anyRight
        }
    }

    public var title: String {
        switch self {
        case .anyRight: return "Any right-hand Alt, Command or Control"
        case .rightOption: return "Right Option (Alt)"
        case .rightCommand: return "Right Command"
        case .rightControl: return "Right Control"
        case .fn: return "Fn"
        case .chord(let c): return c.display
        }
    }
    /// The line on the bar when idle. The default must stay word for word what it always said.
    public var hint: String {
        switch self {
        case .anyRight: return "Hold right Alt to talk, or double-tap it"
        case .rightOption: return "Hold right Option to talk, or double-tap it"
        case .rightCommand: return "Hold right Command to talk, or double-tap it"
        case .rightControl: return "Hold right Control to talk, or double-tap it"
        case .fn: return "Hold Fn to talk, or double-tap it"
        case .chord(let c): return "Hold \(c.display) to talk"
        }
    }
    /// Right Alt reads as Option or Command depending on the keyboard's settings, so the default takes both.
    public var keyCodes: Set<UInt16> {
        switch self {
        case .anyRight: return [61, 54, 62]
        case .rightOption: return [61]
        case .rightCommand: return [54]
        case .rightControl: return [62]
        case .fn: return [63]
        case .chord: return []
        }
    }
    /// The modifier bit that says that key is down, or nil when this choice does not use it.
    public func flagBit(for keyCode: UInt16) -> UInt? {
        guard keyCodes.contains(keyCode) else { return nil }
        switch keyCode { case 61: return 0x0008_0000; case 54: return 0x0010_0000; case 62: return 0x0004_0000; default: return 0x0080_0000 }
    }
    public var chord: Chord? { if case .chord(let c) = self { return c } else { return nil } }
    /// Double-tap for always listening needs a key that can be tapped alone.
    public var canDoubleTap: Bool { chord == nil }

    /// A warning for the Settings screen. A blocking one is refused.
    public func conflict(backup: Chord?, inputSourceHeld: Bool = false) -> ShortcutConflict? {
        switch self {
        case .fn: return ShortcutConflict(message: "On many Macs Fn also opens Emoji or Dictation. If that happens, set \u{201C}Press \u{1F310} key to\u{201D} to Do Nothing in Keyboard settings.", blocking: false)
        case .chord(let c): return ShortcutRules.conflict(c, others: backup.map { [$0] } ?? [], inputSourceHeld: inputSourceHeld)
        default: return nil
        }
    }
}

/// The backup shortcut, which works without any permission. Off is allowed.
public enum BackupKey {
    public static func parse(_ s: String?) -> Chord? {
        guard let s else { return .defaultBackup }
        if s == "none" { return nil }
        guard let c = Chord(stored: s), ShortcutRules.conflict(c)?.blocking != true else { return .defaultBackup }
        return c
    }
    public static func stored(_ c: Chord?) -> String { c?.stored ?? "none" }
}
