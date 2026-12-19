import Foundation

/// Decides, while someone is still talking, which part of the sentence is finished and can run now.
public struct Talk: Sendable {
    /// Starts like an order to a computer ("open ...", "okay, play ..."), so an open microphone takes it as a request,
    /// not as talk in the room. Fillers and the app's name in front are skipped.
    public static func soundsLikeCommand(_ text: String) -> Bool {
        let fillers: Set<String> = ["okay", "ok", "now", "so", "and", "please", "hey", "just", "also", "then", "um", "uh", "slipstream", "can", "could", "would", "will", "you", "go", "ahead", "alright", "right", "yes", "yeah"]
        let verbs: Set<String> = ["open", "close", "quit", "play", "join", "start", "stop", "pause", "resume", "search", "find", "look", "click", "press", "type", "write", "draw", "show", "tell", "read", "set", "turn", "mute", "unmute", "launch", "make", "create", "delete", "send", "scroll", "reply", "remind", "add", "take", "guess", "win", "keep", "watch", "count", "switch", "navigate", "copy", "paste", "save", "zoom", "select", "check", "translate", "summarize", "explain",
                                    "refresh", "reload", "restart", "rejoin", "enter", "fill", "pick", "choose", "connect", "disconnect", "download", "install", "move", "drag",
                                    "minimize", "maximize", "hide", "print", "share", "rename", "log", "sign", "enable", "disable", "answer", "call", "bring", "put", "give", "change", "fix", "undo", "redo"]
        let words = text.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
        var i = 0
        while i < words.count, fillers.contains(words[i]) {
            // "go to ..." is a command, not a filler.
            if words[i] == "go", i + 1 < words.count, words[i + 1] == "to" { return true }
            i += 1
        }
        guard i < words.count else { return false }
        if verbs.contains(words[i]) { return true }
        // "refresh it and join a new game": a verb right after "and" or "then" gives it away too.
        if zip(words[i...], words[(i + 1)...]).contains(where: { ["and", "then"].contains($0.0) && verbs.contains($0.1) }) { return true }
        // A question about what is in front of them ("what's on my screen?", "what is this?") has nobody else in the room to answer it.
        let asks: Set<String> = ["what", "what's", "whats", "where", "where's", "which", "how", "how's", "who", "who's", "is", "are", "does", "did", "why"]
        let pointsAtScreen: Set<String> = ["screen", "page", "window", "tab", "computer", "mac", "laptop", "desktop", "app", "video", "this", "here"]
        return asks.contains(words[i]) && words[(i + 1)...].contains { pointsAtScreen.contains($0) }
    }

    public private(set) var used = 0
    static let thought = 1.15
    public init() {}

    private static let joins: Set<String> = ["and", "then", "also", "next"]
    private static let starts: Set<String> = [
        "open", "close", "quit", "search", "find", "look", "go", "scroll", "click", "type", "press", "play", "switch", "select", "copy", "paste", "undo", "zoom", "send", "write", "show", "tell",
    ]
    /// A sentence that stops on one of these is not finished.
    private static let dangling: Set<String> = joins.union(["to", "the", "for", "a", "an", "in", "on", "with", "of", "my", "at", "from", "um", "uh", "or", "but", "this", "that", "is", "into",
        "new", "some", "make", "create", "write", "draw", "open", "find", "search", "type", "say", "called", "named", "about", "like", "don't", "can", "you", "please", "i", "want", "your",
        // Someone about to correct themselves: "open Notes, oh wait", "no, I mean".
        "wait", "oh", "hmm", "hm", "er", "erm", "actually", "sorry", "oops", "no", "hold", "mean", "rather", "instead"])
    /// Words that take back what came before them, so nothing said before them runs on its own.
    static func correcting(_ text: String) -> Bool {
        text.lowercased().contains(#/\b(?:no|oh|wait),? wait\b|\bwait,? no\b|\bi mean\b|\bscratch that\b|\bhold on\b|\bsorry,? (?:i mean|no)\b|\bactually,? (?:no|make it|open|go)\b/#)
    }
    private static func plain(_ w: String) -> String { w.lowercased().trimmingCharacters(in: .punctuationCharacters) }

    struct Clause: Equatable { var text: String; var count: Int }
    static func clauses(_ words: [String]) -> [Clause] {
        var out: [[String]] = [[]]
        for (i, w) in words.enumerated() {
            let p = i > 0 ? words[i - 1] : ""
            if i > 0, starts.contains(plain(w)), joins.contains(plain(p)) || p.hasSuffix(",") || p.hasSuffix(".") { out.append([]) }
            out[out.count - 1].append(w)
        }
        var cs = out.map { ws -> Clause in
            var t = ws
            while let f = t.first, joins.contains(plain(f)) { t.removeFirst() }
            while let l = t.last, joins.contains(plain(l)) { t.removeLast() }
            return Clause(text: t.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",. ")), count: ws.count)
        }
        // A lone "and" left from the part before belongs to what follows.
        if cs.count > 1, cs[0].text.isEmpty { cs[1].count += cs[0].count; cs.removeFirst() }
        // "open X and search Y" is one request, not two: where to search depends on X.
        var i = 0
        while i + 1 < cs.count {
            if ["search", "find", "look"].contains(where: { cs[i + 1].text.lowercased().hasPrefix($0) }), cs[i].text.lowercased().hasPrefix("open ") || cs[i].text.lowercased().hasPrefix("go to ") {
                cs[i] = Clause(text: cs[i].text + " and " + cs[i + 1].text, count: cs[i].count + cs[i + 1].count)
                cs.remove(at: i + 1)
            } else { i += 1 }
        }
        return cs.filter { !$0.text.isEmpty || $0.count > 0 }
    }

    /// `quiet` is how long the voice has been silent. Returns a piece to run now, at most once each.
    public mutating func ready(_ heard: String, quiet: Double, frontApp: String?, page: String?) -> String? {
        let words = heard.split(separator: " ").map(String.init)
        guard words.count > used else { return nil }
        let cs = Self.clauses(Array(words[used...]))
        guard let first = cs.first, !first.text.isEmpty else { return nil }
        // A correction anywhere in what is left: the whole of it goes to the model, which knows what was taken back.
        if Self.correcting(words[used...].joined(separator: " ")) { return pause(words, quiet) }
        let quick = Quick.parse(first.text, frontApp: frontApp, page: page)
        if cs.count > 1 {
            // Another request has begun, so this one can no longer change.
            guard quick != nil else { return pause(words, quiet) }
            used += first.count
            return first.text
        }
        if let quick {
            guard quick.complete, quiet > (first.text.lowercased().hasPrefix("open ") ? 0.6 : 0.45) else { return nil }
            used += first.count
            return first.text
        }
        return pause(words, quiet)
    }
    private mutating func pause(_ words: [String], _ quiet: Double) -> String? {
        let rest = words[used...]
        // People stop to think in the middle of a sentence, for up to about a second. The plan is made meanwhile, so waiting costs little.
        guard quiet > Self.thought, rest.count >= 3, let l = rest.last, !Self.dangling.contains(Self.plain(l)) else { return nil }
        return take(words)
    }
    private mutating func take(_ words: [String]) -> String? {
        var rest = Array(words[min(used, words.count)...])
        used = words.count
        while let f = rest.first, Self.joins.contains(Self.plain(f)) { rest.removeFirst() }
        let t = rest.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",. "))
        return t.isEmpty ? nil : t
    }
    /// Words not acted on yet, for showing on screen.
    public func fresh(_ heard: String) -> String { heard.split(separator: " ").dropFirst(used).joined(separator: " ") }
    /// Forget everything heard so far, such as the app's own voice.
    public mutating func skip(_ heard: String) { used = heard.split(separator: " ").count }
    public static func endsListening(_ s: String) -> Bool {
        let w = s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return w == ["stop", "listening"] || w == ["microphone", "off"] || w == ["mic", "off"]
    }
    /// What would run if the key were released now.
    public func pending(_ heard: String) -> String? {
        var copy = self
        let words = heard.split(separator: " ").map(String.init)
        guard words.count >= used + 2, let l = words.last, !Self.dangling.contains(Self.plain(l)) else { return nil }
        return copy.take(words)
    }
    /// Whatever has not run yet, once the talk key is released. Local pieces still come out one by one.
    public mutating func finish(_ heard: String, frontApp: String?, page: String?) -> [String] {
        let words = heard.split(separator: " ").map(String.init)
        var out: [String] = []
        while words.count > used, !Self.correcting(words[used...].joined(separator: " ")) {
            let cs = Self.clauses(Array(words[used...]))
            guard cs.count > 1, Quick.parse(cs[0].text, frontApp: frontApp, page: page) != nil else { break }
            used += cs[0].count
            out.append(cs[0].text)
        }
        if let t = take(words) { out.append(t) }
        return out
    }

    public enum Reply: Equatable, Sendable { case yes, no, other }
    /// What was said while a question is on screen. In an open room one stray "yes" is not enough to agree to anything.
    public static func reply(_ s: String, room: Bool) -> Reply {
        let w = s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted).filter { !$0.isEmpty }
        guard let first = w.first else { return .other }
        if ["no", "nope", "don't", "dont", "not", "never", "cancel", "stop"].contains(first) || w.prefix(2) == ["do", "not"] { return w.count <= 4 ? .no : .other }
        let yes: Set<String> = ["yes", "yeah", "yep", "ok", "okay", "sure", "allow", "go", "ahead", "do", "it", "please", "send", "once", "that's", "fine", "confirm"]
        guard w.count <= 5, w.allSatisfy(yes.contains), ["yes", "yeah", "yep", "ok", "okay", "sure", "allow", "go", "do", "send", "confirm"].contains(first) else { return .other }
        return room && w.count < 2 ? .other : .yes
    }
    // The words and how they are cleaned come from Freefall (src/freefall/audio/utterance.py), MIT License. See THIRD_PARTY.md.
    private static let stops = Set(["stop", "stop it", "stop now", "stop that", "stop stop", "cancel", "cancel that", "cancel it", "abort", "halt", "never mind", "nevermind", "freeze", "arrête", "arrete", "arrêtez", "arretez", "arrête-toi", "arrête toi", "arrête ça", "stoppe", "annule", "annuler", "para", "pare", "detente", "alto", "cancela", "basta", "parar", "stopp", "abbrechen", "aufhören", "hör auf", "توقف", "وقف", "قف", "أوقف", "اوقف", "كفى", "إلغاء", "الغاء", "ألغ", "الغ", "रुको", "बंद करो", "रुक जाओ", "ruko", "ruk jao", "ruk", "band karo", "bas", "bas karo", "bas bas", "rehne do", "chhodo", "停", "停止", "停下", "别动", "取消", "止めて", "やめて", "ストップ", "止まれ", "멈춰", "그만", "정지", "стоп", "остановись", "хватит", "отмена"].map(bare))
    /// Small letters, no punctuation and no marks above or below the letters.
    private static func bare(_ s: String) -> String {
        let kept = s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }
        return String(String.UnicodeScalarView(kept)).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    public static func meansStop(_ s: String) -> Bool {
        var w = bare(s).split(separator: " ").map(String.init)
        let fillers: Set<String> = ["hey", "ok", "okay", "please", "no", "slipstream"]
        while let f = w.first, fillers.contains(f) { w.removeFirst() }
        while let l = w.last, fillers.contains(l) { w.removeLast() }
        if stops.contains(w.joined(separator: " ")) || (2...3).contains(w.count) && Set(w).count == 1 && stops.contains(w[0]) { return true }
        // "Stop the music" and "cancel my meeting" are requests.
        return (1...3).contains(w.count) && ["stop", "cancel", "wait", "never", "nevermind", "abort", "halt", "freeze"].contains(w[0])
            && w.dropFirst().allSatisfy { ["it", "that", "this", "now", "mind", "there", "everything", "stop", "wait"].contains($0) } && w != ["never"]
    }
}

extension Quick {
    /// More words would not change it, unlike a search or dictated text.
    var complete: Bool {
        guard case .actions(let a) = self else { return true }
        return a.allSatisfy {
            switch $0 {
            case .openApp, .quitApp, .key, .scroll, .closeWindow, .closeTabs: return true
            case .closeWindows(let app): return app != nil
            case .openURL, .visit: return true
            default: return false
            }
        }
    }
}
