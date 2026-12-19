import Foundation

/// Finding and naming files the way people say them. Nothing here changes or deletes a file.
public enum Files {
    /// "~/Desktop/notes" or "Desktop/notes" as a full path inside the home folder, or nil when it points anywhere else.
    public static func path(_ raw: String, home: String) -> String? {
        var s = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        if s.hasPrefix("~/") { s = home + s.dropFirst(1) } else if s == "~" { s = home } else if !s.hasPrefix("/") { s = home + "/" + s }
        let p = URL(fileURLWithPath: s).standardizedFileURL.path
        return p == home || p.hasPrefix(home + "/") ? p : nil
    }
    /// Whether a new file may go here: never hidden files or the Library, where a file can change how the Mac behaves.
    public static func mayWrite(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/")
        return !parts.isEmpty && parts[0].lowercased() != "library" && !parts.contains { $0.hasPrefix(".") }
    }
    /// A script line cannot hold a line break, so it is written as \\n.
    public static func unescape(_ s: String) -> String {
        var out = "", slash = false
        for c in s {
            if slash {
                switch c { case "n": out += "\n"; case "t": out += "\t"; case "\\": out += "\\"; default: out += "\\" + String(c) }
                slash = false
            } else if c == "\\" { slash = true } else { out.append(c) }
        }
        return slash ? out + "\\" : out
    }
    /// The one name that nearly matches, because speech often gets a letter or two wrong. Nil when two are equally close.
    public static func near(_ name: String, in names: [String]) -> String? {
        func plain(_ s: String) -> [Character] { Array(s.lowercased().filter { $0.isLetter || $0.isNumber }) }
        let want = plain(name)
        guard want.count >= 4 else { return nil }
        let close = names.filter { !$0.hasPrefix(".") }.map { n in (n, min(distance(want, plain(n)), distance(want, plain((n as NSString).deletingPathExtension)))) }
            .filter { $0.1 <= max(1, want.count / 5) }.sorted { $0.1 < $1.1 }
        guard let first = close.first, close.count == 1 || close[1].1 > first.1 else { return nil }
        return first.0
    }
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var corner = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, corner + (x == y ? 0 : 1)); corner = up }
        }
        return row[b.count]
    }
    /// Opening one of these runs it, so the user is asked first.
    public static func runs(_ path: String) -> Bool {
        ["app", "command", "sh", "zsh", "bash", "tool", "pkg", "mpkg", "dmg", "scpt", "scptd", "applescript", "workflow", "action", "terminal", "jar", "py", "rb", "pl", "shortcut", "mobileconfig", "prefpane", "webloc", "inetloc", "fileloc"]
            .contains((path as NSString).pathExtension.lowercased())
    }
    /// The best of several files found by name: exact name first, then the shortest path, which is the least buried.
    public static func best(_ found: [String], name: String) -> String? {
        func plain(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }
        let want = plain(name)
        func rank(_ p: String) -> Int {
            let last = (p as NSString).lastPathComponent
            return plain(last) == want || plain((last as NSString).deletingPathExtension) == want ? 0 : 1
        }
        return found.filter { !$0.contains("/Library/") && !$0.contains("/node_modules/") && !$0.contains("/.") }
            .min { (rank($0), $0.split(separator: "/").count, $0.count) < (rank($1), $1.split(separator: "/").count, $1.count) }
    }
}
