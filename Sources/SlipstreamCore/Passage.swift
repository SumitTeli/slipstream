import Foundation

/// Finds the words the user means inside a longer text, so exactly those can be selected.
public enum Passage {
    /// Letters and digits only, each with its place in the text. Quotes, line breaks and capitals differ too easily between what was said and what is written.
    private static func bare(_ s: String) -> [(c: Character, at: Int, end: Int, starts: Bool, ends: Bool)] {
        var out: [(c: Character, at: Int, end: Int, starts: Bool, ends: Bool)] = [], at = 0, gap = true
        for c in s {
            let n = c.utf16.count
            if c.isLetter || c.isNumber {
                for f in String(c).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) { out.append((f, at, at + n, gap, false)) }
                gap = false
            } else if c != "'", c != "\u{2019}" {
                if !gap { out[out.count - 1].ends = true }
                gap = true
            }
            at += n
        }
        if !out.isEmpty { out[out.count - 1].ends = true }
        return out
    }
    public static func same(_ a: String, _ b: String) -> Bool { bare(a).map(\.c) == bare(b).map(\.c) }

    /// The AI likes to finish a sentence the user only said part of. When most of the chosen words were said in a row and the rest not at all,
    /// only the said ones are meant. "The sentence with ..." names far fewer words than it means, and stays as it is.
    public static func asSaid(_ chosen: String, request: String) -> String {
        func words(_ s: String) -> [(w: String, r: Range<String.Index>)] {
            s.matches(of: #/[\p{L}\p{N}]+(?:['\u{2019}][\p{L}\p{N}]+)*/#).map { (String(String($0.output).lowercased().filter { $0.isLetter || $0.isNumber }), $0.range) }
        }
        let c = words(chosen), said = words(request).map(\.w)
        guard c.count > 2 else { return chosen }
        var best = 0..<0
        for i in c.indices { for j in said.indices {
            var n = 0
            while i + n < c.count, j + n < said.count, c[i + n].w == said[j + n] { n += 1 }
            if n > best.count { best = i..<(i + n) }
        } }
        let rest = c.indices.filter { !best.contains($0) }.map { c[$0].w }
        guard best.count >= 2, best.count < c.count, best.count * 5 >= c.count * 3, rest.allSatisfy({ !said.contains($0) }) else { return chosen }
        return String(chosen[c[best.lowerBound].r.lowerBound..<c[best.upperBound - 1].r.upperBound])
    }

    /// Every place it occurs, as UTF-16 ranges. Whole words win over parts of words.
    public static func all(_ want: String, in text: String) -> [NSRange] {
        let w = bare(want).map(\.c), t = bare(text)
        guard !w.isEmpty, t.count >= w.count else { return [] }
        let full = text as NSString, tail = want.trimmingCharacters(in: .whitespacesAndNewlines).last.map { !$0.isLetter && !$0.isNumber } ?? false
        var whole: [NSRange] = [], part: [NSRange] = [], i = 0
        while i + w.count <= t.count {
            guard t[i].c == w[0], (1..<w.count).allSatisfy({ t[i + $0].c == w[$0] }) else { i += 1; continue }
            var r = NSRange(location: t[i].at, length: t[i + w.count - 1].end - t[i].at)
            // "... think?" with its question mark, when that was asked for.
            if tail, r.upperBound < full.length, let last = want.trimmingCharacters(in: .whitespacesAndNewlines).last, full.substring(from: r.upperBound).first == last { r.length += String(last).utf16.count }
            if t[i].starts, t[i + w.count - 1].ends { whole.append(r) } else { part.append(r) }
            i += w.count
        }
        return whole.isEmpty ? part : whole
    }
    /// `which` counts from 1; 0 is the last one. A count that is too high came from words elsewhere on the page, so it means the last one here.
    public static func find(_ want: String, which: Int = 1, in text: String) -> NSRange? {
        let a = all(want, in: text)
        return which == 0 ? a.last : a.indices.contains(which - 1) ? a[which - 1] : a.last
    }
    /// The same words can stand in two fields, such as a subject and the message. The one with the cursor wins, then letter for letter, then the earlier one.
    public static func order(_ want: String, _ texts: [String], cursorInFirst: Bool = false) -> [Int] {
        let w = want.trimmingCharacters(in: .whitespacesAndNewlines)
        let hits = texts.indices.filter { !all(want, in: texts[$0]).isEmpty }
        let first = cursorInFirst ? hits.filter { $0 == 0 } : [], rest = hits.filter { !first.contains($0) }
        return first + rest.filter { texts[$0].contains(w) } + rest.filter { !texts[$0].contains(w) }
    }
}
