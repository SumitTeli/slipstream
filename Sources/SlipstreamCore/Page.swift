import Foundation

/// The text of a whole page, also the part further down, cut to what is worth sending.
public enum Page {
    /// What the browser's own field is called in the list of controls. By its usual name it looks like the search box of the site.
    public static let addressBar = "Address bar of the browser (addresses and Google only, not a search of this site)"
    /// The readable lines of a page fetched without a browser, with the addresses of its links.
    public static func lines(html: String, base: URL?) -> [String] {
        func gsub(_ s: String, _ p: String, _ t: String) -> String { s.replacingOccurrences(of: p, with: t, options: [.regularExpression, .caseInsensitive]) }
        var s = String(html.prefix(3_000_000))
        for tag in ["script", "style", "noscript", "svg", "template", "head"] { s = gsub(s, "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)\\s*>", tag == "head" ? "" : " ") }
        s = gsub(s, "<!--[\\s\\S]*?-->", "")
        s = s.components(separatedBy: .newlines).joined(separator: " ")
        // Links keep their address; the rest of the tags only mark where a line ends.
        var out = "", rest = s[...]
        let link = #/<a\b[^>]*?href\s*=\s*["']?([^"'\s>]+)[^>]*>(.*?)<\/a\s*>/#.ignoresCase()
        while let m = rest.firstMatch(of: link) {
            out += rest[..<m.range.lowerBound]
            let name = plain(gsub(String(m.2), "<[^>]+>", " ")), to = URL(string: plain(String(m.1)), relativeTo: base)?.absoluteString ?? ""
            out += name.isEmpty ? " " : to.hasPrefix("http") && to.count < 220 ? " [\(name)](\(to)) " : " \(name) "
            rest = rest[m.range.upperBound...]
        }
        s = out + rest
        s = gsub(s, "</?(p|div|li|ul|ol|tr|table|h[1-6]|br|section|article|header|footer|nav|main|dt|dd|option|form|blockquote|figcaption)\\b[^>]*>", "\n")
        s = gsub(s, "</t[dh]\\s*>", "  ")
        s = gsub(s, "<[^>]+>", "")
        return s.components(separatedBy: "\n").map(plain).filter { !$0.isEmpty }
    }
    private static func plain(_ s: String) -> String {
        var t = s
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&rsquo;", "\u{2019}"), ("&ndash;", "\u{2013}"), ("&mdash;", "\u{2014}"), ("&hellip;", "\u{2026}"), ("&pound;", "\u{A3}"), ("&euro;", "\u{20AC}")] { t = t.replacingOccurrences(of: a, with: b) }
        t = t.replacing(#/&#(x?)([0-9A-Fa-f]{1,6});/#) { m in UInt32(m.2, radix: m.1.isEmpty ? 10 : 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "" }
        return t.replacingOccurrences(of: "&amp;", with: "&").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    /// Only public web addresses: never this Mac, the home network or a file.
    public static func mayFetch(_ raw: String) -> URL? {
        guard let u = URL(string: raw), ["http", "https"].contains(u.scheme?.lowercased()), let raw = u.host()?.lowercased(), u.user == nil else { return nil }
        // "intranet.local." is "intranet.local"; a number in any form ("0x7f.1") or a home-network name is this Mac or the next one.
        let h = raw.hasSuffix(".") ? String(raw.dropLast()) : raw
        guard h.contains("."), ![".local", ".internal", ".home.arpa", ".localhost", ".lan", ".home", ".corp", ".intranet"].contains(where: h.hasSuffix),
              h.firstMatch(of: #/^(0x[0-9a-f]+|[0-9]+)(\.(0x[0-9a-f]+|[0-9]+))*$|:|^\[/#) == nil else { return nil }
        return u
    }
    /// The address with its filters, dates and page numbers, without anything that could let someone in.
    public static func address(_ u: URL) -> String? {
        guard var c = URLComponents(url: u, resolvingAgainstBaseURL: false), ["http", "https"].contains(u.scheme) else { return nil }
        c.user = nil; c.password = nil; c.fragment = nil
        let secret = #/token|secret|passw|session|sid$|auth|code|sig|key|state|nonce|email|phone|^utm_|clid$|^ei$|^ved$/#.ignoresCase()
        c.queryItems = c.queryItems?.filter { $0.name.firstMatch(of: secret) == nil && ($0.value ?? "").count <= 60 && Secrets.scrub($0.value ?? "") == ($0.value ?? "").split(separator: " ").joined(separator: " ") }
        if c.queryItems?.isEmpty == true { c.queryItems = nil }
        return c.string.flatMap { $0.count <= 700 ? $0 : nil }
    }
    public static func excerpt(_ lines: [String], find: String?, limit: Int = 14_000) -> String {
        var clean: [String] = []
        for l in lines {
            let t = l.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, t != clean.last { clean.append(t) }
        }
        guard !clean.isEmpty else { return "(no readable text; use the screenshot)" }
        guard let find, !find.trimmingCharacters(in: .whitespaces).isEmpty else { return cut(clean, limit) }
        // "lassi, price": any of them. "vegetarian thali": both words, or else the rarest one that is there.
        let wanted = find.lowercased().split { ",;|".contains($0) }.map { $0.split(separator: " ").map(String.init) }.filter { !$0.isEmpty }
        func rows(_ test: (String) -> Bool) -> [Int] { clean.indices.filter { test(clean[$0].lowercased()) } }
        var hits = rows { l in wanted.contains { $0.allSatisfy { l.contains($0) } } }
        if hits.isEmpty { hits = wanted.flatMap { $0 }.filter { $0.count > 3 }.map { w in rows { $0.contains(w) } }.filter { !$0.isEmpty }.min { $0.count < $1.count } ?? [] }
        guard !hits.isEmpty else { return "\"\(find)\" is nowhere on this page. The page has \(clean.count) lines, starting: " + cut(clean, 600) }
        var out: [String] = [], last = -1
        for h in hits {
            for i in max(last + 1, h - 3)...max(last + 1, min(clean.count - 1, h + 3)) where i < clean.count { if i > last + 1, last >= 0 { out.append("...") }; out.append(clean[i]); last = i }
        }
        return cut(out, limit)
    }
    private static func cut(_ lines: [String], _ limit: Int) -> String {
        var out = "", n = 0
        for l in lines {
            if out.count + l.count > limit { return out + "(\(lines.count - n) more lines; ask again with find)" }
            out += l + "\n"; n += 1
        }
        return out
    }
}
