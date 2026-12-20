import Foundation

/// Simple requests that need no model at all.
public enum Instant {
    /// "left, down, left, up" as arrow keys, when that is all that was said.
    public static func keys(_ raw: String) -> [String]? {
        let w = raw.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let map = ["left": "Left", "right": "Right", "up": "Up", "down": "Down", "enter": "Return", "space": "space"]
        let k = w.compactMap { map[$0] }
        return !w.isEmpty && w.count <= 30 && k.count == w.count ? k : nil
    }
    public static func parse(_ raw: String) -> Action? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Quoted words are something to type or find, never a shortcut. Names with an apostrophe ("open Joe's Notes") still open.
        let quoted = text.contains(where: { "\"\u{201C}\u{201D}\u{2018}".contains($0) }) || text.contains(#/(?:^|\s)'|'(?:\s|$)/#)
        let s = said(text)
        if let x = spoken(s) { return x }
        if quoted, browserPhrase(s) != nil || ["undo", "undo that", "undo it", "undo this", "copy", "paste", "select all", "select everything"].contains(s) { return nil }
        if let k = browserPhrase(s) { return .key(k, times: 1) }
        if let m = s.wholeMatch(of: #/(?:set |turn |change )?(?:the )?(?:volume|sound) (?:to |at )?(\d{1,3})(?: ?%| percent)?/#), let v = Int(m.1), v <= 100 { return .volume(v) }
        if ["mute", "mute the sound", "mute the volume", "mute sound", "mute volume"].contains(s) { return .volume(0) }
        switch s {
        case "scroll down": return .scroll(.down, amount: 8, at: nil, modifiers: [])
        case "scroll up": return .scroll(.up, amount: 8, at: nil, modifiers: [])
        case "next tab": return .key("ctrl+Tab", times: 1)
        case "previous tab", "last tab": return .key("ctrl+shift+Tab", times: 1)
        case "close tab", "close the tab", "close this tab": return .key("cmd+w", times: 1)
        case "close window", "close the window", "close this window", "close that window": return .closeWindow
        case "close all tabs", "close all tab", "close all the tabs", "close all my tabs", "close every tab", "close all of the tabs", "close the tabs", "close all open tabs": return .closeTabs
        case "close all windows", "close all the windows", "close all my windows", "close every window", "close everything", "close all": return .closeWindows(app: nil)
        case "zoom in": return .key("cmd+=", times: 1)
        case "zoom out": return .key("cmd+-", times: 1)
        case "undo", "undo that", "undo it", "undo this", "deshacer", "deshace", "deshacer eso", "deshace eso": return .key("cmd+z", times: 1)
        case "copy": return .key("cmd+c", times: 1)
        case "paste": return .key("cmd+v", times: 1)
        case "select all", "select everything": return .key("cmd+a", times: 1)
        default: break
        }
        // "open X" only when X is a short name; anything with more to do goes to the model.
        if s.hasPrefix("open ") {
            let name = String(s.dropFirst(5))
            let words = name.split(separator: " ")
            let more: Set<Substring> = ["and", "then", "to", "in", "on", "the", "my", "a", "new", "file", "folder", "with"]
            if (1...3).contains(words.count), words.allSatisfy({ !more.contains($0) }) { return .openApp(name) }
        }
        // "close all Chrome windows", "close all windows in Chrome"
        if s.hasPrefix("close all ") {
            var w = s.dropFirst(10).split(separator: " ").map(String.init)
            if w.count >= 3, w[0] == "windows", ["in", "of", "from"].contains(w[1]) { w.removeFirst(2) } else if w.count >= 2, w.last == "windows" { w.removeLast() } else { return nil }
            return (1...3).contains(w.count) && !w.contains("the") ? .closeWindows(app: w.joined(separator: " ")) : nil
        }
        for verb in ["close ", "quit ", "exit "] where s.hasPrefix(verb) {
            var words = s.dropFirst(verb.count).split(separator: " ").map(String.init)
            if words.first == "the" { words.removeFirst() }
            if words.last == "app" { words.removeLast() }
            // "close this window" or "close the second one" is about something on screen, not an app.
            let vague: Set<String> = ["this", "that", "it", "all", "window", "windows", "tab", "tabs", "everything", "popup", "and", "then", "one", "my"]
            if (1...3).contains(words.count), words.allSatisfy({ !vague.contains($0) }) { return .quitApp(words.joined(separator: " ")) }
        }
        return nil
    }

    /// Lower case, without "please" and end punctuation.
    public static func said(_ raw: String) -> String {
        // Freefall #422: a tab, a no-break space or a run of spaces between words is still one space.
        let one = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        var s = one.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?, "))
        if s.hasPrefix("please ") { s = String(s.dropFirst(7)) }
        if s.hasSuffix(" please") { s = String(s.dropLast(7)).trimmingCharacters(in: CharacterSet(charactersIn: ", ")) }
        return s
    }
    /// Browser words, as Freefall's instant.py has them: outside a browser the same keys do something else
    /// (cmd+[ outdents code, cmd+t opens fonts, cmd+r runs), so there the model decides.
    public static func browserPhrase(_ raw: String) -> String? {
        let s = raw.precomposedStringWithCanonicalMapping
        if s.wholeMatch(of: #/find|find (?:on|in) (?:this |the )?page|(?:open|show) (?:the )?find(?: bar)?|search (?:on )?(?:this|the) page|abr[ea] (?:la )?barra de b[uú]squeda|buscar en (?:la|esta) p[aá]gina/#) != nil { return "cmd+f" }
        if s.wholeMatch(of: #/(?:go )?back|go back a page|(?:ir )?atr[aá]s|vuelve atr[aá]s|volver(?: atr[aá]s)?|regresar/#) != nil { return "cmd+[" }
        if s.wholeMatch(of: #/go forward|(?:ir )?adelante|avanzar/#) != nil { return "cmd+]" }
        if s.wholeMatch(of: #/(?:reload|refresh)(?: (?:the|this) (?:page|tab)| page| tab)?|(?:recarga|recargar|actualiza|actualizar)(?: (?:la|esta) p[aá]gina)?/#) != nil { return "cmd+r" }
        if s.wholeMatch(of: #/(?:open |create |make )?(?:a )?new tab|(?:abr[ea] )?(?:una )?nueva pesta[nñ]a/#) != nil { return "cmd+t" }
        return nil
    }

    // The grammar below follows Freefall's instant.py (MIT, Copyright (c) 2026 Freefall contributors).

    /// The last scroll and when it ran, so "again" and "a little more" mean something for 15 seconds.
    nonisolated(unsafe) public static var lastScroll: (at: Double, dir: ScrollDirection, amount: Int)?
    nonisolated(unsafe) static var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    private static let numbers = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5]
    /// About 85 percent of a window, so a little of what was read stays in view.
    public static let page = 7

    static func spoken(_ s: String) -> Action? {
        func scroll(_ d: String, _ n: Int) -> Action { .scroll(d == "up" ? .up : .down, amount: max(1, n), at: nil, modifiers: []) }
        if let m = s.wholeMatch(of: #/scroll (up|down)(?: (?:by )?(\d{1,3})(?: (?:times|notches|steps|lines))?| (a (?:little )?bit|a little(?: more)?|a (?:little )?bit more|a lot|more))/#) {
            if let n = m.2 { return (1...30).contains(Int(n) ?? 0) ? scroll(String(m.1), Int(n)!) : nil }
            let w = String(m.3 ?? "")
            return scroll(String(m.1), w.contains("lot") ? 20 : w == "more" ? 8 : 2)
        }
        if let m = s.wholeMatch(of: #/(?:scroll|go|move) (up|down) (?:by )?(?:(half) (?:a |of a )?|(a|one|two|three|four|five|\d{1,2}) (?:full |whole |entire )?)(?:page|screen)s?/#) {
            if m.2 != nil { return scroll(String(m.1), page / 2) }
            let w = String(m.3 ?? "a"), n = numbers[w] ?? Int(w) ?? 0
            return (1...10).contains(n) ? scroll(String(m.1), n * page) : nil
        }
        if let m = s.wholeMatch(of: #/page (up|down)/#) { return scroll(String(m.1), page) }
        let last = lastScroll.flatMap { clock() - $0.at <= 15 && clock() >= $0.at ? $0 : nil }
        if s.wholeMatch(of: #/(?:another|one more|next) (?:full )?(?:page|screen)|another(?: one)?/#) != nil {
            if let l = last { return .scroll(l.dir, amount: l.amount, at: nil, modifiers: []) }
            return s.contains("page") || s.contains("screen") ? scroll("down", page) : nil
        }
        if let l = last {
            if s.wholeMatch(of: #/again|once more|one more time|keep going|keep scrolling|scroll more|more/#) != nil { return .scroll(l.dir, amount: l.amount, at: nil, modifiers: []) }
            if s.wholeMatch(of: #/(?:a )?(?:little|tiny|bit|wee)(?: bit)? more/#) != nil { return .scroll(l.dir, amount: max(1, l.amount / 2), at: nil, modifiers: []) }
        }
        if let m = s.wholeMatch(of: #/(?:(?:go|switch) to )?(?:the )?(next|previous|prev|last) tab/#) { return .key(m.1 == "next" ? "ctrl+Tab" : "ctrl+shift+Tab", times: 1) }
        if let m = s.wholeMatch(of: #/(?:press|hit|hotkey) (?:the )?(.+?)(?: keys?)?/#) {
            let words = String(m.1).split { " +".contains($0) }
            guard (1...5).contains(words.count) else { return nil }
            let chord = words.joined(separator: "+")
            // A lone letter or word is more likely the name of a button.
            guard words.count > 1 || words[0].count > 1, (try? Keys.parse(chord)) != nil else { return nil }
            return .key(chord, times: 1)
        }
        if let m = s.wholeMatch(of: #/(double[ \-]?click|right[ \-]?click|click)(?: (?:here|there|it|that))?/#) {
            return .click(m.1.hasPrefix("right") ? .right : .left, count: m.1.hasPrefix("double") ? 2 : 1, at: nil, modifiers: [])
        }
        return nil
    }
    /// The words to type, when that is plainly all that was asked. "Type a reply to Anna" is a job, not words.
    static func dictated(_ rest: String) -> String? {
        let t = rest.trimmingCharacters(in: .whitespaces)
        for (a, b) in [("\"", "\""), ("'", "'"), ("\u{201C}", "\u{201D}")] where t.count > 2 && t.hasPrefix(a) && t.hasSuffix(b) { return String(t.dropFirst().dropLast()) }
        if t.firstMatch(of: #/^(a|an|the|my|some|this|that|new)\b/#.ignoresCase()) != nil { return nil }
        if t.firstMatch(of: #/\b(and|then|in|into|on|onto|to|with|for|from|at|about|after|before|until|so|that|which|if)\b|[,;:!?]/#.ignoresCase()) != nil { return nil }
        return t.isEmpty ? nil : t
    }
}
