import AppKit
import os
import SlipstreamCore
import SwiftUI

/// The newer settings, kept apart from the older ones in Claude.swift.
extension Settings {
    static var talkKey: TalkKey { TalkKey(stored: store.string(forKey: "talkKey")) }
    /// Nil when the backup shortcut is switched off.
    static var backupKey: Chord? { BackupKey.parse(store.string(forKey: "backupKey")) }
    static var tolerance: Tolerance { Tolerance(stored: store.string(forKey: "tolerance")) }
}

extension Notification.Name {
    /// Sent with `object: true` while a shortcut is being recorded, so the shortcuts the app has registered do not fire meanwhile.
    static let recordingShortcut = Notification.Name("dev.slipstream.recordingShortcut")
}

/// The first-run notice. Nothing is sent until it is accepted; a request that needs to send waits here and carries on afterwards.
enum Agreement {
    nonisolated(unsafe) static var interactive = false
    nonisolated(unsafe) static var present: @Sendable () -> Void = {}
    /// The company now chosen, or the server's own name for an address the user typed.
    static var recipient: String {
        let p = Settings.provider
        return p.isClaude ? "Anthropic" : p.isPlan ? "OpenAI (your ChatGPT plan)" : p.id == "custom" ? URL(string: Settings.base(p))?.host() ?? "your own server" : p.name
    }
    private static let all = OSAllocatedUnfairLock<[String: Consent]>(initialState: [:])
    private static var key: String { Settings.provider.isClaude ? "disclosure" : "disclosure." + recipient }
    /// Agreeing to one company says nothing about another.
    static var consent: Consent {
        let k = key
        return all.withLock { d in
            if let c = d[k] { return c }
            let c = Consent(accepted: Settings.store.object(forKey: k) as? Int, save: { Settings.store.set($0, forKey: k) })
            d[k] = c
            return c
        }
    }
    static var accepted: Int? { Settings.store.object(forKey: key) as? Int }
    /// Tests of the agent talk to a fake server on this Mac, and the command line has nobody to ask.
    private static var exempt: Bool { !interactive || Settings.provider.isLocal || ProcessInfo.processInfo.environment["SLIPSTREAM_TEST_PORT"] != nil }
    /// For callers that must not wait: speculation and the standing watcher.
    static var ok: Bool { exempt || consent.isAccepted }
    static func ensure() async throws { if !exempt { try await consent.agreed(present: present) } }
}

/// Shared by the windows in this file group, so they look alike.
enum Style {
    static let radius: CGFloat = 10
    static let card = Color.primary.opacity(0.06)
}

/// What macOS itself does with Control-Space on this Mac, read from its own preferences (never ours).
enum MacKeys {
    static func holdsInputSwitch(_ c: Chord) -> Bool {
        let hot = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        let sources = CFPreferencesCopyAppValue("AppleEnabledInputSources" as CFString, "com.apple.HIToolbox" as CFString) as? [[String: Any]]
        return SystemShortcuts.holds(c, symbolicHotKeys: hot, keyboardSources: SystemShortcuts.keyboardSources(sources))
    }
}
