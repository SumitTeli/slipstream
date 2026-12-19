import Foundation

/// Running a script straight from the network, however it is spelled: `curl x | sh`, `| /bin/bash`, `| env -i sh`,
/// `sh -c "$(curl x)"`, `bash <(curl x)`, `curl x | python3 -`. Checking a download (`curl x | shasum`,
/// `curl x | python3 -m json.tool`) is not. Ported as is from Freefall's gate.py `_REMOTE_SCRIPT`
/// (MIT License, Copyright (c) 2026 Freefall contributors), where each part is explained.
public enum Remote {
    static let shell = #"(?:(?:ba|z|da|k|a|c|tc|mk|ya)?sh|fish)\b"#
    static let fetch = #"\b(?:curl|wget)\b"#
    static let interp = #"(?:python[0-9.]*|perl[0-9.]*|ruby|node(?:js)?|php[0-9.]*|osascript)\b"#
    static let ps = #"(?:pwsh|powershell)(?:\.exe)?\b"#
    static let stdin = #"(?:-|/dev/stdin|/dev/fd/0|/proc/self/fd/0)(?=\s|$|[;&|)])"#
    static let end = #"(?=\s*+(?:[;&|)#\r\n]|[0-9]*+>(?!=)|$))"#
    static let stdinInterp = #"\#(interp)(?:\s++(?:-(?![a-z0-9]*[cemrp])[a-z0-9]++|--(?!eval|print|command)[\w-]++))*+"#
        + #"(?:(?:\s++--)?\s++\#(stdin)|\#(end))"#
        + #"|\#(ps)(?:\s++-(?!(?:c|command|commandwithargs|cwa|e|ec|encodedcommand|f|file)\b)\w++"#
        + #"(?:\s++(?!-)[^\s;&|()<>]++)?)*+"#
        + #"(?:\s++(?:-(?:c|command|f|file)\s++)?\#(stdin)|\#(end))"#
    static let wrap = #"(?:env|command|exec|nohup|xargs|busybox|nice|setsid|time|stdbuf|timeout|sudo|doas|caffeinate|unbuffer|arch|ionice|chrt|flock)"#
    static let pipe = #"(?<!\|)(?<!\|\s)\|(?!\|)&?"#
    static let path = #"[^\s|;&()<>`]*/"#
    static let target = #"(?:[({]\s*+)*+"#
        + #"(?:(?:(?:\#(path))?\#(wrap)\b[^|;&()\r\n]*?\s)?"#
        + #"(?:(?:\#(path))?\#(shell)|["']?\$\{?SHELL\b"#
        + #"|(?:source|\.)\s++(?:/dev/stdin|/dev/fd/0|/proc/self/fd/0|-)(?=\s|$|[;&|)])"#
        + #"|"[^"\r\n]*/\#(shell)"|'[^'\r\n]*/\#(shell)'"#
        + #"|(?:`|\$\()[^`)|;&\r\n]*?\b\#(shell))"#
        + #"|(?:(?:\#(path))?\#(wrap)\b(?:\s++(?:-[^\s]++|[0-9.]++|(?!-)[^\s/|;&()]*+/[^\s]*+))*\s++)?"#
        + #"(?:\#(path))?[\w.-]*+(?:[?*]|\[[^\]\s/]++\])[\w.?*\[\]-]*+(?=\s|$|[;&|)]))"#
    static let interpTarget = #"(?:[({]\s*+)*+(?:(?:\#(path))?\#(wrap)\b[^|;&()\r\n]*?\s)?(?:\#(path))?(?:\#(stdinInterp))"#
    static let open = #"(?:\$\(|<\(|(?<![\w\]])=\(|`)"#
    static let starter = #"(?:\b\#(shell)|\beval\b|\bsource\b|(?:^|(?<=[\s;&|(]))\.(?=\s))"#
    static let interpRuns = #"(?<!-)\b(?:\#(interp)|\#(ps))(?:\s++-[\w-]++)*+(?:\s++-(?=\s))?(?:\s*+(?:<<<|<)\s*+|\s++)["']?\#(open)[^)`]*?\#(fetch)"#
    static let between = #"(?:(?!\#(open)|\#(starter))[^;&|\r\n]|(?:\$\(|<\(|(?<![\w\]])=\()[^)]*+\)|`[^`]*+`)*?"#
    static let remote = #"\#(fetch)(?:(?!\#(fetch))[^\r\n])*?(?:\#(pipe)|>\()\s*+\#(target)"#
        + #"|\#(starter)\#(between)\#(open)[^)`]*?\#(fetch)"#
        + #"|\#(fetch)\s++[^|\s](?:(?!\#(fetch))[^\r\n])*?(?:\#(pipe)|>\()\s*+\#(interpTarget)"#
        + #"|\#(interpRuns)"#
    /// Freefall's DENY_TEXT: erasing, sudo, a fork bomb, wiping a disk, turning off System Integrity Protection, or a remote script.
    static let danger = try! NSRegularExpression(pattern: #"(rm\s+-[a-z]*r[a-z]*f|rm\s+-[a-z]*f[a-z]*r|\bsudo\b|\bmkfs\b|\bdd\s+if=|:\(\)\s*\{|\#(remote)|\bdiskutil\s+erase|csrutil\s+disable)"#,
                                                 options: [.caseInsensitive, .anchorsMatchLines])

    /// Undoes the shell's ways of hiding a word, for this check only: `${IFS}` as a space, a line continuation,
    /// and quotes inside a word (`ba''sh`, `c"u"rl`, `'sh'`).
    static func normal(_ text: String) -> String {
        var out = text.replacing(#/\$\{IFS\}|\$IFS/#, with: " ").replacing(#/\\\r?\n/#, with: " ")
        for p in [#"(?<=\w)(?:''|"")(?=\w)"#, #"(?<=\w)["']|["'](?=\w)"#] {
            out = try! NSRegularExpression(pattern: p).stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "")
        }
        return out
    }
    /// The shell joins a continued line with nothing between, so "su\" Return "do ls" is "sudo ls".
    static func joined(_ text: String) -> String { text.replacing(#/\\\r?\n/#, with: "") }

    private static let ansi = try! NSRegularExpression(pattern: #"\$'((?:[^'\\]|\\.)*)'"#, options: .dotMatchesLineSeparators)
    private static let locale = try! NSRegularExpression(pattern: #"\$"([^"]*)""#)
    private static let escape = try! NSRegularExpression(pattern: #"\\(?:x([0-9a-fA-F]{1,2})|u([0-9a-fA-F]{1,4})|U([0-9a-fA-F]{1,8})|([0-7]{1,3})|c(.?)|(.))"#, options: .dotMatchesLineSeparators)
    /// What bash makes of the escapes inside $'...': \x73, \163 (and \563, cut to a byte), \u0073, \cX, and a NUL, which ends the string.
    static func ansiC(_ body: String, cutAtNul: Bool) -> String {
        var out = "", i = body.startIndex
        let ns = body as NSString
        for m in escape.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: NSRange(i..., in: body).location, length: m.range.location - NSRange(i..., in: body).location))
            i = Range(m.range, in: body)!.upperBound
            func g(_ n: Int) -> String? { m.range(at: n).location == NSNotFound ? nil : ns.substring(with: m.range(at: n)) }
            var code: UInt32?
            if let h = g(1) { code = UInt32(h, radix: 16) } else if let h = g(2) ?? g(3) { code = UInt32(h, radix: 16) }
            else if let o = g(4) { code = UInt32(o, radix: 8).map { $0 & 0xFF } }
            else if let c = g(5) { code = c.unicodeScalars.first.map { $0.value & 0x1F } ?? 0 }
            else if let e = g(6) { out += ["n": "\n", "t": "\t", "r": "\r", "a": "", "b": "", "e": "", "f": "", "v": ""][e] ?? e; continue }
            guard let code else { continue }
            if code == 0 { if cutAtNul { return out }; continue }
            if let u = Unicode.Scalar(code) { out.unicodeScalars.append(u) }
        }
        return out + body[i...]
    }
    /// The text with every $'...' and $"..." spelled out, the way bash runs it.
    static func spelled(_ text: String, cutAtNul: Bool) -> String {
        var out = text
        for r in [ansi, locale] {
            let ns = out as NSString
            var parts: [String] = [], last = 0
            for m in r.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
                parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                let body = ns.substring(with: m.range(at: 1))
                parts.append(r === ansi ? ansiC(body, cutAtNul: cutAtNul) : body)
                last = m.range.location + m.range.length
            }
            parts.append(ns.substring(from: last)); out = parts.joined()
        }
        return out
    }
    /// Every escape decoded wherever it stands and every quote dropped: a rougher reading, for strings whose quotes do not pair up.
    static func rough(_ text: String) -> String {
        let decoded = ansiC(text.replacingOccurrences(of: "$'", with: "").replacingOccurrences(of: "$\"", with: ""), cutAtNul: false)
        return decoded.filter { $0 != "'" && $0 != "\"" }
    }
    /// A backslash before a letter or a dash does nothing in the shell: `\bash`, `rm \-rf`, `rm -\rf`.
    static func unescaped(_ text: String) -> String { text.replacing(#/\\(?=[A-Za-z\-])/#, with: "") }

    /// Accent marks stuck on a letter ("sh\u{301}") and invisible format characters do nothing to the shell's reading of the
    /// word,. Python's word edges fall before such a mark; Apple's regex counts it as
    /// part of the word, so it is taken off here.
    static func bare(_ text: String) -> String {
        // Letters written in one piece ("ś") stay as they are: the shell does not read them as plain ones either.
        String(String.UnicodeScalarView(text.precomposedStringWithCanonicalMapping.unicodeScalars.filter {
            ![.nonspacingMark, .enclosingMark, .spacingMark, .format].contains($0.properties.generalCategory)
        }))
    }
    /// Each way of reading the text is checked, so another reading can only add a match. Like Freefall, never laxer than the plain text.
    public static func dangerous(_ text: String) -> Bool {
        var readings: Set<String> = [text]
        for t in [text, joined(text), bare(text), joined(bare(text))] {
            for cut in [true, false] { let s = spelled(t, cutAtNul: cut); readings.formUnion([s, normal(s), unescaped(normal(s))]) }
            readings.formUnion([normal(t), unescaped(normal(t)), rough(t), unescaped(rough(t))])
        }
        return readings.contains { t in danger.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    }
}
