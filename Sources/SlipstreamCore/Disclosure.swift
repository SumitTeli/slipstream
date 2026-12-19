import Foundation

// Adapted from Freefall (MIT License, Copyright (c) 2026 Freefall contributors): the first-run disclosure that names what is sent and to whom,
// shown once before anything is sent (app/Sources/FreefallCore/Disclosure.swift). See THIRD_PARTY.md.

/// What Slipstream tells people about the data it sends, and when they must have read it.
public enum Disclosure {
    /// Raise this when the wording changes in a way people must agree to again.
    public static let version = 1
    /// Who gets what is sent. Each company is agreed to on its own.
    public static let recipient = "Anthropic"

    public struct Item: Equatable, Sendable { public var heading: String, body: String }

    public static let title = "Before Slipstream sends anything"
    public static func intro(_ to: String = recipient) -> String { "Slipstream works by asking an AI what to do. You chose \(to == "Anthropic" ? "Claude, made by Anthropic" : to). Here is exactly what leaves your Mac." }

    /// The plain list. `pageText` is the setting that lets the AI read the text of the window in front.
    public static func items(pageText: Bool = true, to: String = recipient) -> [Item] {
        [
            Item(heading: "Words", body: "What you asked, as text, and the words of anything you said while \u{201C}always listening\u{201D} is on (that includes other people it hears). Sent to \(to)."),
            Item(heading: "Screen text", body: pageText
                 ? "The titles of your open windows, the names of buttons and fields and the text in the window in front. Sent to \(to)."
                 : "The titles of your open windows and the names of buttons and fields. The text inside the window stays here, because you turned it off. Sent to \(to)."),
            Item(heading: "Pictures", body: "When a request needs to see the screen, a picture of that display. Sent to \(to). Nothing from apps and sites on your private list is sent, unless their window is visible beside the one you are using."),
            Item(heading: "Web pages", body: "To answer questions, Slipstream may open and read web pages from this Mac, like a browser. What it reads is sent to \(to) with your question."),
            Item(heading: "Your voice", body: "Stays on this Mac. Your speech is turned into words here, and the sound is never sent anywhere."),
        ]
    }
    public static let footer = "Nothing is sent until you agree. You can read this again any time in Settings."
    public static let accept = "I understand"
    public static let decline = "Not now"

    /// One text with all of it, for tests and for VoiceOver.
    public static func fullText(pageText: Bool = true, to: String = recipient) -> String {
        ([title, intro(to)] + items(pageText: pageText, to: to).map { "\($0.heading): \($0.body)" } + [footer]).joined(separator: "\n")
    }

    /// Whether the notice must be shown before anything is sent. `accepted` is the version the user agreed to, if any.
    /// Someone who used the app before this existed has none, so they see it once too.
    public static func needed(accepted: Int?) -> Bool { (accepted ?? 0) < version }

    /// Whether it opens by itself at launch: for anyone who already uses the app. A new person sees it when they first set up the key or ask for something.
    public static func showAtLaunch(accepted: Int?, hasKey: Bool, usedBefore: Bool) -> Bool {
        needed(accepted: accepted) && (hasKey || usedBefore)
    }
}

/// The agreement, kept apart from the screen so it can be tested. Thread safe: requests wait for it from background tasks.
public final class Consent: @unchecked Sendable {
    public enum State: Equatable, Sendable { case waiting, accepted, declined }
    private let lock = NSLock()
    private var current: State
    private let save: (Int) -> Void
    /// `accepted`: the version stored from before. `save`: how an acceptance is kept.
    public init(accepted: Int?, save: @escaping (Int) -> Void) {
        current = Disclosure.needed(accepted: accepted) ? .waiting : .accepted
        self.save = save
    }
    public var state: State { lock.withLock { current } }
    public var isAccepted: Bool { state == .accepted }
    public func accept() { lock.withLock { current = .accepted }; save(Disclosure.version) }
    /// "Not now": requests that need to send something fail with a plain message, and the next one asks again.
    public func decline() { lock.withLock { if current == .waiting { current = .declined } } }
    /// A new request asks again after a "Not now".
    public func askAgain() { lock.withLock { if current == .declined { current = .waiting } } }

    /// Returns once the user has agreed. Throws on "Not now". Cancelling the task ends the wait, and the request is not lost: it just stops waiting.
    public func agreed(present: @Sendable () -> Void, poll: Duration = .milliseconds(150)) async throws {
        if isAccepted { return }
        askAgain()
        present()
        while true {
            switch state {
            case .accepted: return
            case .declined: throw ConsentDeclined()
            case .waiting: try await Task.sleep(for: poll)
            }
        }
    }
}
public struct ConsentDeclined: Error, CustomStringConvertible, Sendable {
    public init() {}
    public var description: String { "Slipstream waits for your OK before sending anything. Read what is sent in Settings, then try again." }
}
