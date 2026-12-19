import Foundation

/// What the second recogniser wrote for the same words. The two count words differently, so each keeps its own place.
public struct SecondEar: Sendable {
    private var used = 0
    public init() {}
    private static func words(_ s: String) -> [Substring] { s.split(separator: " ") }
    /// Its words since the last request.
    public func fresh(_ all: String) -> String { Self.words(all).dropFirst(used).joined(separator: " ") }
    /// Takes them. `rest`: words of the first recogniser still waiting. Then the two cannot be lined up, and nothing is taken.
    public mutating func take(_ all: String, rest: String) -> String? {
        guard rest.trimmingCharacters(in: CharacterSet(charactersIn: " .,")).isEmpty else { return nil }
        let t = fresh(all)
        used = Self.words(all).count
        return t
    }
    /// Only worth showing when it differs, and when it is about the same words at all.
    public static func useful(_ second: String?, besides first: String) -> String? {
        func plain(_ s: String) -> [String] { s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }
        guard let second else { return nil }
        let a = plain(first), b = plain(second)
        guard !b.isEmpty, a.joined() != b.joined(), b.count <= a.count * 3 + 4 else { return nil }
        return String(second.prefix(500))
    }
    /// Names to listen for: short, with letters, each once, the likeliest first.
    public static func names(_ lists: [[String]], limit: Int = 100) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for l in lists { for raw in l {
            let t = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard (3...40).contains(t.count), t.split(separator: " ").count <= 4, t.contains(where: \.isLetter), seen.insert(t.lowercased()).inserted else { continue }
            out.append(t)
            if out.count == limit { return out }
        } }
        return out
    }
}
