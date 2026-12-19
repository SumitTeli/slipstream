import Foundation

// Adapted from Freefall's Executor.didAXInsert (MIT License, Copyright (c) 2026 Freefall contributors).

/// Whether a field now really holds the text that was put in, allowing for what editors change on their own.
public enum Inserted {
    static func normal(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{A0}", with: " ") }
    public static func check(_ text: String, before: String, after: String, more: Bool) -> Bool {
        let t = normal(text), b = normal(before), a = normal(after)
        guard !t.isEmpty, a != b, a.contains(t) else { return false }
        // The words may have been there already; then there must be one more of them.
        return !more || !b.contains(t) || a.components(separatedBy: t).count > b.components(separatedBy: t).count
    }
}

extension Quick {
    /// "Do this in the background": the task without those words, and whether they were there.
    public static func behind(_ s: String) -> (task: String, behind: Bool) {
        let t = s.replacing(#/[,\s]*\b(?:in|on) (?:the )?background\b[,\s]*/#.ignoresCase(), with: " ").trimmingCharacters(in: .whitespaces)
        // "Make the background blue" and "a picture in the background" are about something else.
        guard t != s.trimmingCharacters(in: .whitespaces), t.split(separator: " ").count >= 2, s.firstMatch(of: #/(?:image|picture|photo|color|colour|wallpaper|music)\b.{0,20}\bbackground/#.ignoresCase()) == nil else { return (s, false) }
        return (t, true)
    }
}
