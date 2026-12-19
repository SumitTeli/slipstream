import Foundation

/// Text from the screen (a control's name, a window title) as the model is shown it: one line,
/// no invisible characters, so a name can neither hide its words nor fake another line of the list.
/// Rules from Freefall's elements._clean_text (MIT).
public enum ShownText {
    public static let cap = 200
    public static func clean(_ raw: String) -> String {
        var out = String.UnicodeScalarView(), space = false
        for u in raw.unicodeScalars {
            let cat = u.properties.generalCategory
            if [.format, .control, .lineSeparator, .paragraphSeparator, .spaceSeparator].contains(cat) || u.properties.isWhitespace {
                // Line, space and control characters become one space; invisible ones go.
                if cat != .format { space = !out.isEmpty }
                continue
            }
            if (0xFE00...0xFE0F).contains(u.value) { continue }
            if space { out.append(" "); space = false }
            out.append(u)
        }
        return String(String(out).prefix(cap))
    }
}

/// The name a press at a point goes by, read from the element there upward.
public enum ControlName {
    /// A window's or page's title says nothing about one icon in it.
    static let stops: Set<String> = ["AXWindow", "AXWebArea", "AXApplication"]
    /// `next` gives the element under the point, then its parent, and so on, each with its own name if it has one.
    /// A text field (`isText`) is named by its title, never by what was typed in it, so `next` passes that.
    public static func pick(_ next: () -> (role: String, name: String?)?, actionable: Set<String>, isText: Set<String>) -> String? {
        var fallback: String?
        for _ in 0..<4 {
            guard let (role, name) = next() else { break }
            if isText.contains(role) { return name ?? "text field" }
            if fallback == nil { fallback = name }
            if actionable.contains(role) {
                if let n = name ?? fallback { return n }
                // An icon with no name: the group around it says what it is for (Freefall's ElementContext.ancestor).
                for _ in 0..<4 {
                    guard let (r, n) = next(), !stops.contains(r) else { return nil }
                    if let n { return n }
                }
                return nil
            }
        }
        return fallback
    }
}
