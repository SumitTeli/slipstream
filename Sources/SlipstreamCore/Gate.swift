import Foundation

public struct GateContext: Sendable {
    public var label: String?
    public var secureField: Bool
    public var bundleID: String?
    /// The file about to be written is already there.
    public var exists: Bool
    /// What the dialog around the button says, and the site in front.
    public var dialog: String?
    public var host: String?
    public init(label: String? = nil, secureField: Bool = false, bundleID: String? = nil, exists: Bool = false, dialog: String? = nil, host: String? = nil) {
        self.exists = exists; self.dialog = dialog; self.host = host; self.label = label; self.secureField = secureField; self.bundleID = bundleID
    }
}

public enum Verdict: Equatable, Sendable {
    case allow
    case confirm(String)
    case deny(String)
}

/// Local rules only, so ordinary actions never wait on a model call.
public enum Gate {
    /// Chat in a browser: Return sends the message.
    static let chatSites: Set<String> = ["app.slack.com", "web.whatsapp.com", "discord.com", "web.telegram.org", "messages.google.com", "teams.microsoft.com", "www.messenger.com", "www.linkedin.com", "www.instagram.com"]
    /// Mail: Return is a new line, or takes over an address. Only Command-Return sends.
    static func isMail(_ host: String?) -> Bool { host.map { $0.lowercased().contains("mail") || $0.lowercased().hasPrefix("outlook.") } ?? false }
    static let mailApps: Set<String> = ["com.apple.mail", "com.microsoft.outlook"]
    /// Whether a plain Return may send what is in a message box here. In mail it never does.
    public static func returnSends(host: String?, app: String?) -> Bool { !isMail(host) && !mailApps.contains(app?.lowercased() ?? "") }
    static let messaging = [
        "com.apple.mobilesms", "com.apple.mail", "com.tinyspeck.slackmacgap", "net.whatsapp.whatsapp",
        "com.hnc.discord", "ru.keepcoder.telegram", "org.telegram.desktop", "com.microsoft.teams2",
        "com.microsoft.outlook", "org.whispersystems.signal-desktop",
    ]
    static let shells = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
    ]

    /// Stands for the red button of a window, which closes it just like Command-W.
    public static let closeWindow = "\u{1}close window"
    /// What is risky about pressing this, if anything: its own name, or the dialog it answers.
    static func risk(_ c: GateContext, _ request: String) -> String? {
        let label = c.label ?? ""
        if Risk.risky(label) {
            // Asked to log in, pressing "Log in" is the request itself.
            if Risk.signsIn(label) && Risk.signsIn(request) { return nil }
            // Asked to send or submit, a plain "Submit" or "Send" is the request too; "Submit payment" still asks.
            if PlanLine.asksToSend(request), sendWords(label).isEmpty { return nil }
            return label
        }
        if let d = c.dialog, Risk.risky(d), !Risk.backsOut(label) { return (label.isEmpty ? "the button" : label) + " in \u{201C}" + d.prefix(80) + "\u{201D}" }
        return nil
    }

    /// Asked about a press on something without a name.
    public static let unnamed = "Click something I can't read, while doing what you asked"
    /// The press cannot be read, so what was asked for is all there is to judge. Asking to send or sign in is already the yes for that part.
    static func sendWords(_ s: String) -> String { s.replacing(#/(?i)\b(send|sent|post|submit|reply|forward|publish|tweet)(s|ing)?\b/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
    static func riskyTask(_ request: String) -> Bool {
        let asked = PlanLine.asksToSend(request) ? sendWords(request) : request
        return Risk.risky(asked) && !Risk.signsIn(asked)
    }
    static func erases(_ text: String) -> Bool { text.firstMatch(of: wipes) != nil }
    private static let wipes = #/(?i)\brm\s+-(?=\w*r)(?=\w*f)\w+|\bsudo\s+rm\b|\bmkfs\b|\bdd\s+if=.*of=\/dev/#
    /// Terminals and old protocols read these control characters as the end of a line too.
    static func breaks(_ c: Character) -> Bool { c.isNewline || ["\u{3}", "\u{1C}", "\u{1D}", "\u{1E}"].contains(c) }

    /// Asking to close an app is already permission to close it. macOS still offers to save open work.
    static func askedToClose(_ request: String) -> Bool {
        let w = request.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        return ["close", "quit", "exit"].contains(where: w.contains) && !w.contains("not") && !w.contains("don")
    }

    /// `request` is what the user said, never text from the screen.
    public static func check(_ action: Action, _ c: GateContext, request: String = "") -> Verdict {
        let app = c.bundleID?.lowercased() ?? ""
        switch action {
        case .click, .pressElement, .mouseDown, .mouseUp:
            if c.label == closeWindow { return askedToClose(request) ? .allow : .confirm("Close this window") }
            if let what = risk(c, request) { return .confirm("Click \"\(what.prefix(150))\"") }
            if case .click = action, c.label == nil, riskyTask(request) { return .confirm(unnamed) }
            return .allow
        case .drag, .stroke:
            if let label = c.label, Risk.risky(label) { return .confirm("\(action.isStroke ? "Draw over" : "Drag onto") \"\(label.prefix(60))\"") }
            return .allow
        case .type(let text), .paste(let text):
            if c.secureField { return .deny("Slipstream does not type into password fields. Ask the user to do it.") }
            // Space and Return press the button that has the keyboard.
            if !text.isEmpty, text.allSatisfy({ $0.isWhitespace || breaks($0) }), c.label != nil, let what = risk(c, request) { return .confirm("Press \"\(what.prefix(150))\"") }
            if text.firstMatch(of: wipes) != nil { return .confirm("Type a command that erases files") }
            if Remote.dangerous(text) { return .confirm("Type a command that runs as administrator, erases a disk or runs a script from the internet: \(text.prefix(120))") }
            if text.contains(where: breaks) {
                if mailApps.contains(app) || isMail(c.host) { return .allow }
                // A line break typed into a chat is Return: it sends, as much as pressing the key does.
                if let h = c.host, chatSites.contains(h.lowercased()), !PlanLine.asksToSend(request) { return .confirm("Send this message on \(h)") }
                return submit(app)
            }
            return .allow
        case .key(let k, _), .holdKey(let k, _):
            if Keys.isSystemChord(k) { return .deny("System chord (lock, log out or Force Quit) is never sent") }
            if case .holdKey = action, Keys.flag(k) != nil { return .allow }
            guard let combo = try? Keys.parse(k) else { return .deny("Unknown key \(k)") }
            if Keys.submits(combo) {
                if c.label != nil, let what = risk(c, request) { return .confirm("Press Return on \"\(what.prefix(150))\"") }
                let hard = combo.flags.contains(.maskCommand) || combo.flags.contains(.maskControl)
                if mailApps.contains(app) || isMail(c.host) {
                    return hard && !PlanLine.asksToSend(request) ? .confirm("Send this email") : .allow
                }
                if let h = c.host, chatSites.contains(h.lowercased()), !PlanLine.asksToSend(request) { return .confirm("Send this message on \(h)") }
                let plain = submit(app)
                if plain == .allow, combo.flags.contains(.maskCommand), !PlanLine.asksToSend(request) { return .confirm("Send or submit with \(k)") }
                return plain
            }
            if combo.named == 49, let what = risk(c, request) {
                return .confirm("Press Space on \"\(what.prefix(150))\"")
            }
            if combo.flags.contains(.maskCommand) {
                if combo.named == 51 || combo.named == 117 { return .confirm("Delete with \(k)") }
                if combo.character == "q", !askedToClose(request) { return .confirm("Quit the app (\(k))") }
                // The same as close_window and close_tabs, which ask unless closing was asked for.
                if combo.character == "w", !askedToClose(request) { return .confirm("Close with \(k)") }
                if combo.character == "d", combo.flags.contains(.maskShift), ["", "com.apple.mail"].contains(app) { return .confirm("Send this email") }
            }
            return .allow
        case .writeFile(let p, _): return c.exists ? .confirm("Replace \((p as NSString).lastPathComponent)") : .allow
        case .openFile(let p, _): return Files.runs(p) ? .confirm("Run \((p as NSString).lastPathComponent)") : .allow
        case .closeWindow: return askedToClose(request) ? .allow : .confirm("Close this window")
        case .closeTabs: return askedToClose(request) || request.lowercased().hasPrefix("all tab") ? .allow : .confirm("Close all tabs")
        // One misheard word here would clear the whole desk, so this always asks once.
        case .closeWindows(nil): return .confirm("Close every window in all apps")
        case .closeWindows(let app?): return askedToClose(request) ? .allow : .confirm("Close all \(app) windows")
        case .quitApp(let name): return askedToClose(request) ? .allow : .confirm("Close \(name)")
        default:
            return .allow
        }
    }

    private static func submit(_ app: String) -> Verdict {
        if messaging.contains(app) { return .confirm("Press Return in a messaging app (may send)") }
        if shells.contains(app) { return .confirm("Run a command in the terminal") }
        return .allow
    }
}
