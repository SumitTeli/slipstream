import Foundation

/// Only fixed computer vocabulary: keys, scrolling, apps, windows, exact control names, typed-out addresses.
/// What a person means is the model's job, so no sites, services or topics belong here.
public enum Quick: Equatable, Sendable {
    case actions([Action])
    case click(String)

    /// Filled from macOS at launch with every installed app that opens web pages.
    nonisolated(unsafe) public static var browserIDs: Set<String> = ["com.apple.safari"]
    /// Words that mean a second request follows, which only the model can plan.
    static let verbs: Set<String> = [
        "click", "open", "go", "scroll", "type", "press", "play", "send", "buy", "book", "find", "tell", "show", "copy", "download", "save",
        "add", "create", "write", "close", "select", "pick", "choose", "summarize", "read", "give", "compare", "check", "get", "make", "put", "then", "hit", "search",
    ]

    /// "www.example.com" and "m.example.com" are the same site.
    public static func sameSite(_ a: String?, _ b: String?) -> Bool {
        func root(_ h: String?) -> String? { h.map { $0.lowercased().split(separator: ".").suffix(2).joined(separator: ".") } }
        guard let x = root(a), !x.isEmpty else { return false }
        return x == root(b)
    }
    /// A new tab has nothing on it to lose.
    static func blank(_ host: String?) -> Bool { host.map { ["", "newtab", "new-tab-page"].contains($0.lowercased()) } ?? false }

    public static func isBrowser(_ bundleID: String?) -> Bool { bundleID.map { browserIDs.contains($0.lowercased()) } ?? false }

    /// `page` is the host of the page in front, when a browser is in front and it could be read.
    public static func parse(_ raw: String, frontApp: String?, page: String? = nil) -> Quick? {
        let text = tidy(raw)
        if let a = Instant.parse(text) {
            if Instant.browserPhrase(Instant.said(text)) != nil, !isBrowser(frontApp) { return nil }
            return .actions([a])
        }
        if let k = Instant.keys(text) { return .actions(k.map { .key($0, times: 1) }) }
        if let site = after(text, ["go to ", "open "]), site.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil,
           !site.lowercased().hasSuffix(".app") { return .actions([place(.openURL("https://" + site.lowercased(), app: nil), frontApp: frontApp, page: page)]) }
        if let t = after(text, ["type "]).flatMap(Instant.dictated) { return .actions([.type(t)]) }
        if var t = after(text, ["click on the ", "click on ", "click the ", "click ", "press the "]), !chained(t) {
            for end in [" button", " link", " tab", " checkbox"] where t.lowercased().hasSuffix(end) { t = String(t.dropLast(end.count)) }
            if !t.isEmpty, t.split(separator: " ").count <= 5 { return .click(t) }
        }
        return nil
    }

    /// The app to open while the user is still talking: "open Safari and ..." can no longer change its first half.
    public static func early(_ partial: String) -> String? { split(tidy(partial))?.app }

    /// Exactly one control with that name, or nothing.
    public static func match(_ name: String, in labels: [String]) -> Int? {
        let want = plain(name)
        let hits = labels.indices.filter { !want.isEmpty && plain(labels[$0]) == want }
        return hits.count == 1 ? hits[0] : nil
    }

    private static func plain(_ s: String) -> String {
        s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    private static func tidy(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while let l = t.last, ".!?,".contains(l) { t.removeLast() }
        if t.lowercased().hasPrefix("please ") { t = String(t.dropFirst(7)) }
        return t
    }
    private static func after(_ s: String, _ starts: [String]) -> String? {
        let low = s.lowercased()
        return starts.first { low.hasPrefix($0) && s.count > $0.count }.map { String(s.dropFirst($0.count)) }
    }
    private static func split(_ s: String) -> (app: String, rest: String)? {
        guard let body = after(s, ["open "]) else { return nil }
        let words = body.split(separator: " ").map(String.init)
        guard let i = words.firstIndex(where: { ["and", "then"].contains($0.lowercased().trimmingCharacters(in: .punctuationCharacters)) }),
              (1...3).contains(i), i + 1 < words.count else { return nil }
        let app = words[..<i].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ","))
        guard case .openApp? = Instant.parse("open " + app) else { return nil }
        var rest = Array(words[(i + 1)...])
        if rest.first?.lowercased() == "then" { rest.removeFirst() }
        return rest.isEmpty ? nil : (app, rest.joined(separator: " "))
    }
    private static func chained(_ s: String) -> Bool {
        let w = s.lowercased().components(separatedBy: CharacterSet(charactersIn: " ,")).filter { !$0.isEmpty }
        return w.indices.dropLast().contains { ["and", "then"].contains(w[$0]) && verbs.contains(w[$0 + 1]) }
    }
}
