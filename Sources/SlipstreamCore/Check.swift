import Foundation

/// What the window in front looked like at one moment.
public struct Look: Equatable, Sendable {
    public var app: String
    public var host: String?
    public var title: String
    public var fingerprint: Int
    public init(app: String, host: String?, title: String, fingerprint: Int) {
        self.app = app; self.host = host; self.title = title; self.fingerprint = fingerprint
    }
}

/// Decides on the Mac, with no AI, whether the last step visibly worked.
/// Returns what looks wrong, or nil. It only raises doubts; the AI then looks again.
public enum Check {
    /// A page still loading shows no title, or only its own address. It may yet move to another site, so it is not judged yet.
    public static func loading(after action: Action, _ now: Look) -> Bool {
        switch action {
        case .openURL, .visit:
            guard let host = now.host?.lowercased(), !host.isEmpty else { return true }
            let t = now.title.lowercased().trimmingCharacters(in: .whitespaces)
            return t.isEmpty || t.hasPrefix(host) || t.hasPrefix("http") || t == "untitled" || t == "new tab"
        default: return false
        }
    }
    public static func problem(after action: Action, before: Look, now: Look) -> String? {
        switch action {
        case .openURL(let u, _), .visit(let u):
            let want = URL(string: u)?.host()
            guard let host = now.host else { return nil }
            if failedPage(now.title) { return "the page shows an error: \(now.title)" }
            return Quick.sameSite(host, want) || sameName(host, want) ? nil : "it landed on \(host.isEmpty ? "an empty page" : host) instead of \(want ?? "the site")"
        case .raise(_, let name, _), .openApp(let name):
            return now.app.isEmpty || matches(now.app, name) ? nil : "\(now.app) is in front, not \(name)"
        case .pressElement, .click:
            return now == before ? "nothing on screen changed" : failedPage(now.title) ? "the page shows an error: \(now.title)" : nil
        case .key(let k, _):
            // Copy and similar shortcuts change nothing you can see; Return should.
            guard let c = try? Keys.parse(k), Keys.submits(c) else { return nil }
            return now == before ? "nothing on screen changed" : nil
        default: return nil
        }
    }
    /// Text counts as typed when the field holds it. Fields that reformat, such as phone numbers, still match on letters and digits.
    public static func holds(_ field: String, _ typed: String) -> Bool {
        func bare(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }
        let want = bare(typed)
        return want.isEmpty || bare(field).contains(want)
    }
    /// google.com sends people to google.co.in, and youtu.be to youtube.com. Same name, other ending.
    static func sameName(_ a: String, _ b: String?) -> Bool {
        func names(_ h: String) -> [String] { h.lowercased().split(separator: ".").dropLast().map(String.init).filter { $0.count >= 4 } }
        let x = names(a), y = names(b ?? "")
        // A short link has no name to compare, so it may lead anywhere.
        return b != nil && y.isEmpty || x.contains { p in y.contains { p.hasPrefix($0) || $0.hasPrefix(p) } }
    }
    /// The words of a browser's own page for an address that does not work.
    public static func browserError(_ words: [String]) -> String? {
        let marks = ["can\u{2019}t be reached", "can't be reached", "server ip address could not be found", "dns_probe", "err_name_not_resolved", "err_connection", "server not found", "hmm. we\u{2019}re having trouble finding that site", "can\u{2019}t find the server", "can't find the server"]
        return words.first { w in let l = w.lowercased(); return marks.contains { l.contains($0) } }.map { String($0.prefix(80)) }
    }
    static func failedPage(_ title: String) -> Bool {
        let t = title.lowercased()
        return ["404", "page not found", "can\u{2019}t be reached", "can't be reached", "server not found", "can\u{2019}t open the page", "problem loading page", "access denied"].contains { t.contains($0) }
    }
    static func matches(_ app: String, _ name: String) -> Bool {
        let a = app.lowercased(), n = name.lowercased()
        return a == n || a.split(separator: " ").contains(Substring(n)) || n.contains(a)
    }
}
