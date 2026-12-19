import Foundation

/// One line from the fast lane. Model output is untrusted, so it passes the same checks as any other action.
public enum PlanLine: Equatable, Sendable {
    case action(Action)
    case done(String)
    case look
    /// Plan again once the new page or window has appeared.
    case next
    /// Overheard talk that was not meant for the app.
    case ignore
    case remember(String)
    /// Drawing: point at a control, say something beside it, change colour, wipe.
    case show(Int, String)
    case window(Int)
    /// Free text on screen. The same name replaces it.
    case write(String, String)
    case erase(String)
    case picture(String, svg: String)
    case size(String)
    /// Text or a picture written on screen earlier, moved to a part of the screen.
    case place(String, String)
    case rule(Rule)
    case chase
    case explain(String)
    case color(String)
    case clear

    public static func parse(_ raw: String) throws -> PlanLine? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return nil }
        let cut = line.firstIndex(of: " ") ?? line.endIndex
        let verb = String(line[..<cut]), rest = String(line[cut...]).trimmingCharacters(in: .whitespaces)
        switch verb {
        case "look": return .look
        case "next": return .next
        case "ignore": return .ignore
        case "clear": return rest.isEmpty ? .clear : nil
        case "explain": return rest.isEmpty ? nil : .explain(String(Plain.label(rest).prefix(320)))
        case "color":
            guard Ink.rgb(rest) != nil else { throw ActionError("color needs #rrggbb") }
            return .color(rest)
        case "write", "erase":
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard let name = parts.first else { throw ActionError("\(verb) needs a name") }
            if verb == "erase" { return .erase(name) }
            guard parts.count == 2 else { throw ActionError("write needs a name and text") }
            return .write(name, String(Plain.label(parts[1]).prefix(300)).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: " / ", with: "\n").trimmingCharacters(in: CharacterSet(charactersIn: "/ \"")))
        case "picture":
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { throw ActionError("picture needs a name and a drawing") }
            return .picture(parts[0], svg: try Picture.clean(parts[1]))
        case "place":
            let parts = rest.lowercased().split(separator: " ").map(String.init)
            guard parts.count == 2, ["center", "centre", "middle", "top", "bottom", "left", "right", "corner"].contains(parts[1]) else { throw ActionError("place needs a name and center, top, bottom, left, right or corner") }
            return .place(parts[0], parts[1] == "centre" || parts[1] == "middle" ? "center" : parts[1])
        case "size":
            guard ["small", "medium", "large", "huge"].contains(rest) else { throw ActionError("Bad size") }
            return .size(rest)
        case "chase": return .chase
        case "watch": return rest.isEmpty ? nil : .rule(.judge(String(rest.prefix(300))))
        case "whenever":
            let parts = rest.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].count > 1 else { throw ActionError("whenever needs text | press or say") }
            if parts[1] == "press" { return .rule(.appears(parts[0], say: nil)) }
            guard parts[1].hasPrefix("say "), parts[1].count > 4 else { throw ActionError("whenever needs press or say") }
            return .rule(.appears(parts[0], say: String(parts[1].dropFirst(4).prefix(120))))
        case "window":
            guard let n = Int(rest) else { throw ActionError("window needs a number") }
            return .window(n)
        case "show":
            let parts = rest.split(separator: " ", maxSplits: 1)
            guard let f = parts.first, let id = Int(f) else { throw ActionError("show needs a number") }
            return .show(id, parts.count > 1 ? String(Plain.label(String(parts[1])).prefix(90)) : "Here")
        case "remember": return rest.isEmpty ? nil : .remember(String(rest.prefix(160)))
        case "close_tabs": return .action(.closeTabs)
        case "move_window": return .action(try ActionParser.parse(toolset: nil, name: "move_window", input: ["to": rest]))
        case "close_windows":
            guard !rest.isEmpty, rest.count <= 60 else { throw ActionError("close_windows needs an app or all") }
            return .action(rest.lowercased() == "all" ? .closeWindows(app: nil) : rest.lowercased() == "front" ? .closeWindow : .closeWindows(app: rest))
        case "done": return .done(rest)
        case "open_url": return .action(try ActionParser.parse(toolset: nil, name: "open_url", input: ["url": rest]))
        case "volume": return .action(try ActionParser.parse(toolset: nil, name: "set_volume", input: ["percent": Int(rest.trimmingCharacters(in: CharacterSet(charactersIn: " %"))) ?? -1]))
        case "open_app": return .action(try ActionParser.parse(toolset: nil, name: "open_app", input: ["name": rest]))
        case "quit_app": return .action(try ActionParser.parse(toolset: nil, name: "quit_app", input: ["name": rest]))
        case "make_folder": return .action(try ActionParser.parse(toolset: nil, name: "make_folder", input: ["path": rest]))
        case "write_file":
            let parts = rest.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            return .action(try ActionParser.parse(toolset: nil, name: "write_file", input: ["path": parts[0], "text": parts.count > 1 ? Files.unescape(parts[1]) : ""]))
        case "open_file":
            let parts = rest.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return .action(try ActionParser.parse(toolset: nil, name: "open_file", input: ["path": parts.first ?? "", "app": parts.count > 1 ? parts[1] : ""]))
        case "press":
            guard let id = Int(rest) else { throw ActionError("press needs a number") }
            return .action(try ActionParser.parse(toolset: nil, name: "press_element", input: ["id": id]))
        case "select", "select_last":
            return .action(try ActionParser.parse(toolset: nil, name: "select_text", input: ["text": Files.unescape(rest.trimmingCharacters(in: CharacterSet(charactersIn: "| "))), "which": verb == "select" ? 1 : 0]))
        case "paste": return .action(try ActionParser.parse(toolset: nil, name: "paste_text", input: ["text": Files.unescape(rest)]))
        case "type": return .action(try ActionParser.parse(toolset: "computer", name: "type", input: ["text": Files.unescape(rest)]))
        case "key":
            _ = try Keys.parse(rest)
            return .action(.key(rest, times: 1))
        case "scroll":
            guard let d = ScrollDirection(rawValue: rest.lowercased()) else { throw ActionError("Bad scroll direction") }
            return .action(.scroll(d, amount: 8, at: nil, modifiers: []))
        // Exact lowercase verbs only: a stray sentence such as "Type is..." must never act.
        default: return nil
        }
    }

    /// Nothing but easily undone steps, each understood, and a plain ending. Such a plan needs no second thoughts.
    public static func plain(_ lines: [String]) -> Bool {
        var all: [PlanLine] = []
        for l in lines where !l.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let p = try? parse(l) else { return false }
            all.append(p)
        }
        guard all.count > 1, case .done(let end)? = all.last, !end.hasSuffix("?") else { return false }
        return all.dropLast().allSatisfy { (p: PlanLine) -> Bool in
            switch p {
            case .window, .action(.openApp), .action(.openURL), .action(.openFile), .action(.pressElement), .action(.key), .action(.select), .action(.scroll): return true
            default: return false
            }
        }
    }
    /// After moving to another window or page, control numbers still mean the old one.
    /// Anything that relies on them has to wait for a fresh look.
    public static func moves(_ a: Action) -> Bool {
        switch a {
        case .raise, .openApp, .openURL, .visit, .openFile, .scroll, .moveWindow: return true
        // Return sends a form or adds an item, and the list moves.
        case .key(let k, _): return (try? Keys.parse(k)).map(Keys.submits) ?? false
        default: return false
        }
    }
    /// Whether the user's words ask for a message to go out, rather than just be written.
    public static func mentionsSending(_ said: String) -> Bool {
        let t = " " + said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted).filter { !$0.isEmpty }.joined(separator: " ") + " "
        guard !["don't send", "do not send", "dont send", "not send", "without sending", "don't post", "don't submit"].contains(where: { t.contains(" \($0) ") }) else { return false }
        return ["send", "ask", "post", "submit", "reply", "answer", "tell", "enter", "search", "publish", "comment", "tweet", "run", "generate", "say"].contains { t.contains(" \($0) ") }
    }
    /// Stricter, for the safety check: the words themselves ask for a message to go to people. "Ask", "search" or "tell me" do not.
    public static func asksToSend(_ said: String) -> Bool {
        guard mentionsSending(said) else { return false }
        let t = " " + said.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }.joined(separator: " ") + " "
        return ["send", "sent", "post", "submit", "reply", "respond", "answer", "forward", "publish", "comment", "tweet", "message", "text"].contains { t.contains(" \($0) ") }
    }
    /// The quick step only knows the top of a page, so from it "there is none" is a guess.
    public static func comesUpEmpty(_ reply: String) -> Bool {
        guard !reply.hasSuffix("?") else { return false }
        let w = Set(reply.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted))
        return !w.isDisjoint(with: ["no", "not", "isn't", "aren't", "doesn't", "don't", "can't", "cannot", "couldn't", "missing", "nothing", "unable", "none"])
    }
    /// Orders such as "don't send it" are answered with a no, and rightly so.
    public static func asksSomething(_ request: String) -> Bool {
        let w = request.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
        return !w.contains("don't") && !w.contains("not") && w.contains { ["what", "who", "when", "where", "which", "how", "why", "is", "are", "any", "tell", "find", "open", "go", "show", "give", "search", "does", "do", "switch", "change"].contains($0) }
    }
    /// A longer request, or one that took several steps, is where half of it gets forgotten.
    public static func severalParts(_ request: String, steps: Int) -> Bool { steps > 1 || request.split(separator: " ").count > 8 }
    /// Pressing and entering things may lead anywhere. Opening an address or app is checked already.
    public static func needsProof(_ a: Action) -> Bool {
        switch a {
        case .pressElement, .click, .key, .type, .paste: return true
        default: return false
        }
    }
    public var needsFreshLook: Bool {
        switch self {
        case .show, .explain, .action(.pressElement): return true
        default: return false
        }
    }

    /// Only the user's own words may change what is remembered, never something read off the screen.
    /// Every name, address and number in a new memory must come from the user or the page they are on.
    /// Otherwise the model made it up.
    public static func grounded(_ fact: String, in sources: String) -> Bool {
        func squash(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }
        let known = squash(sources)
        // Handles and address parts must match exactly; the sentence around them only mostly.
        let exact = fact.matches(of: #/[@/]([\w\-.]+)/#).map { squash(String($0.1)) }.filter { !$0.hasPrefix("www") }
        let places = exact.filter { part in !["com", "org", "net", "io"].contains { part.hasSuffix($0) } }
        let words = fact.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 }
        guard places.allSatisfy({ known.contains($0) }), !words.isEmpty else { return false }
        return Double(words.filter { known.contains($0) }.count) / Double(words.count) >= (places.isEmpty ? 0.6 : 0.25)
    }
    public static func mayRemember(_ request: String, afterQuestion: Bool) -> Bool {
        let r = " " + request.lowercased() + " "
        return afterQuestion || [" remember ", " always ", " from now on ", " my ", " call ", " i use ", " i prefer "].contains { r.contains($0) }
    }

    public static func same(_ a: String, _ b: String) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }
        return words(a) == words(b)
    }
}

extension Quick {
    /// Same site or an empty tab: reuse the tab in front. Anything else gets its own tab, so no page is lost.
    public static func place(_ a: Action, frontApp: String?, page: String?) -> Action {
        guard case .openURL(let u, nil) = a, isBrowser(frontApp), let host = URL(string: u)?.host() else { return a }
        return sameSite(page, host) || blank(page) ? .visit(u) : a
    }
}

/// A pasted text or file sometimes comes over several lines instead of one. Puts those back together.
public struct LineJoiner {
    static let verbs: Set<String> = ["open_url", "window", "open_app", "volume", "quit_app", "close_windows", "close_tabs", "move_window", "make_folder", "write_file", "open_file", "press", "type", "paste", "key", "scroll", "show", "explain", "write", "picture", "erase", "size", "place", "color", "clear", "whenever", "chase", "watch", "remember", "done", "ignore", "next", "look"]
    private var held: String?
    public init() {}
    public mutating func feed(_ line: String) -> [String] {
        let verb = line.prefix { $0 != " " }
        if let h = held, !Self.verbs.contains(String(verb)) { held = h + "\\n" + line; return [] }
        var out = flush()
        if verb == "paste" || verb == "write_file" { held = line } else { out.append(line) }
        return out
    }
    public mutating func flush() -> [String] { defer { held = nil }; return held.map { [$0] } ?? [] }
}
