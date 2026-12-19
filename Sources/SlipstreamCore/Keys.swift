import CoreGraphics
import Foundation

public struct KeyCombo: Equatable, Sendable {
    public var flags: CGEventFlags
    public var named: CGKeyCode?
    public var character: String?
    public init(flags: CGEventFlags, named: CGKeyCode?, character: String?) {
        self.flags = flags; self.named = named; self.character = character
    }
    public static func == (a: KeyCombo, b: KeyCombo) -> Bool {
        a.flags.rawValue == b.flags.rawValue && a.named == b.named && a.character == b.character
    }
}

public enum Keys {
    static let named: [String: CGKeyCode] = [
        "return": 36, "enter": 36, "kp_enter": 76, "tab": 48, "space": 49, "backspace": 51, "bksp": 51, "delete": 51, "del": 117, "forwarddelete": 117, "ret": 36, "spacebar": 49,
        "arrowleft": 123, "arrowright": 124, "arrowdown": 125, "arrowup": 126, "pgup": 116, "pgdn": 121,
        "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119,
        "page_up": 116, "pageup": 116, "page_down": 121, "pagedown": 121,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101,
        "f10": 109, "f11": 103, "f12": 111,
    ]
    static let symbols: [String: String] = [
        "minus": "-", "plus": "+", "equal": "=", "comma": ",", "period": ".", "slash": "/", "backslash": "\\",
        "semicolon": ";", "apostrophe": "'", "bracketleft": "[", "bracketright": "]", "grave": "`",
    ]

    public static func flag(_ s: String) -> CGEventFlags? {
        switch s.lowercased() {
        case "cmd", "command", "super", "meta", "win": return .maskCommand
        case "ctrl", "control": return .maskControl
        case "alt", "option", "opt": return .maskAlternate
        case "shift": return .maskShift
        default: return nil
        }
    }

    /// Lock screen, log out and Force Quit: never sent, whatever was asked. One of these sent to a single app has locked a Mac.
    /// Read from the words, not the parsed combo, so spellings the parser refuses ("rightcmd", "fn", "Q") are still caught.
    public static func isSystemChord(_ text: String) -> Bool {
        let t = text.count > 1 ? text.replacingOccurrences(of: " ", with: "") : text
        var parts = Set<String>()
        for raw in t.lowercased().split(separator: "+") {
            var p = String(raw)
            for side in ["right", "left"] where p.hasPrefix(side) && p.count > side.count { p = String(p.dropFirst(side.count)) }
            switch p {
            case "fn", "globe": continue
            case "ctrl", "control": parts.insert("control")
            case "alt", "opt", "option": parts.insert("option")
            case "cmd", "command", "super", "meta", "win": parts.insert("cmd")
            case "esc", "escape": parts.insert("escape")
            default: parts.insert(p)
            }
        }
        return [["control", "cmd", "q"], ["cmd", "shift", "q"], ["cmd", "option", "shift", "q"], ["cmd", "option", "escape"], ["cmd", "option", "shift", "escape"]].contains(parts)
    }

    public static func flags(_ mods: [String]) throws -> CGEventFlags {
        try mods.reduce(into: CGEventFlags()) { acc, m in
            guard let f = flag(m) else { throw ActionError("Unknown modifier \(m)") }
            acc.insert(f)
        }
    }

    public static func parse(_ text: String) throws -> KeyCombo {
        let text = text.count > 1 ? text.replacingOccurrences(of: " ", with: "") : text
        if text == "+" { return KeyCombo(flags: [], named: nil, character: "+") }
        var parts = text.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        if text.hasSuffix("++") { parts = Array(parts.dropLast(2)) + ["+"] }
        guard let last = parts.last, !last.isEmpty else { throw ActionError("Bad key \(text)") }
        let flags = try flags(Array(parts.dropLast()))
        let low = last.lowercased()
        if let code = named[low] { return KeyCombo(flags: flags, named: code, character: nil) }
        if let s = symbols[low] { return KeyCombo(flags: flags, named: nil, character: s) }
        if last.count == 1 {
            var f = flags
            if last != low { f.insert(.maskShift) }
            return KeyCombo(flags: f, named: nil, character: low)
        }
        throw ActionError("Unknown key \(text)")
    }

    /// A key to hold down, which may be Shift, Control, Option or Command alone.
    public static func held(_ text: String) throws -> KeyCombo {
        guard let f = flag(text) else { return try parse(text) }
        let code: CGKeyCode = f == .maskCommand ? 55 : f == .maskShift ? 56 : f == .maskAlternate ? 58 : 59
        return KeyCombo(flags: f, named: code, character: nil)
    }

    public static func submits(_ combo: KeyCombo) -> Bool {
        // Control-J and Control-M are Return in a terminal.
        combo.named == 36 || combo.named == 76 || combo.flags.contains(.maskControl) && ["j", "m"].contains(combo.character?.lowercased())
    }
}
