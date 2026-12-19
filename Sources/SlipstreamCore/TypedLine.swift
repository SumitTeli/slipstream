import Foundation

/// The text typed since the last Return in one app. Each piece of typing is checked alone,
/// so a command typed in pieces ("su", then "do ls", then Return) would pass; this reads the
/// whole line when a Return runs it. It only ever turns a yes into a question.
/// Idea from Freefall's typed-line check (MIT); written here from its tests.
public struct TypedLine: Sendable, Equatable {
    /// More than this is not kept; a Return after it asks, since the line can't be read whole.
    public static let cap = 4000
    public private(set) var text = ""
    public private(set) var overflow = false
    public init() {}

    /// What this action adds to the line: its text, or a line break for a Return.
    static func added(_ a: Action) -> String? {
        switch a {
        case .type(let t), .paste(let t): return t
        case .key(let k, let times):
            guard let c = try? Keys.parse(k) else { return nil }
            if Keys.submits(c) { return String(repeating: "\n", count: max(1, times)) }
            return nil
        default: return nil
        }
    }

    /// Splits at each break that runs the line. A backslash just before a break continues it, as the shell does.
    static func split(_ s: String) -> (ran: [String], rest: String) {
        var ran: [String] = [], cur = ""
        for ch in s {
            if Gate.breaks(ch), cur.last != "\\" { ran.append(cur); cur = "" } else { cur.append(ch) }
        }
        return (ran, cur)
    }

    static func harmful(_ line: String) -> Bool { Remote.dangerous(line) || Gate.erases(Remote.joined(line)) }

    /// The verdict for this action, given the line typed before it.
    public func check(_ a: Action, _ base: Verdict) -> Verdict {
        if case .deny = base { return base }
        guard let more = Self.added(a) else { return base }
        let ran = Self.split(text + more).ran
        guard !ran.isEmpty else { return base }
        if overflow { return .confirm("Run a typed line too long to check") }
        if let bad = ran.first(where: Self.harmful) {
            return .confirm("Run the line typed so far, which runs as administrator, erases files or runs a script from the internet: \(Remote.joined(bad).prefix(120))")
        }
        return base
    }

    /// After the action ran.
    public mutating func record(_ a: Action) {
        if case .key(let k, let times) = a, let c = try? Keys.parse(k), c.named == 51, !c.flags.contains(.maskCommand) {
            text.removeLast(min(max(1, times), text.count)); return
        }
        guard let more = Self.added(a) else { return }
        let (ran, rest) = Self.split(text + more)
        if !ran.isEmpty { overflow = false }
        text = rest
        if text.count > Self.cap { text = String(text.prefix(Self.cap)); overflow = true }
    }
}
