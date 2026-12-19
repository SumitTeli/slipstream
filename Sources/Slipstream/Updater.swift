import AppKit
import CryptoKit
import SlipstreamCore

// The steps, the two questions, never during a task, and Return meaning Later come from Freefall
// (app/Sources/FreefallApp/UpdateController.swift). MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.

/// "Check for Updates…" and the daily look the user can turn on. Nothing is asked of GitHub before that.
@MainActor final class Updater: NSObject {
    private enum Step { case idle, checking, found(Update.Manifest), loading(Update.Manifest, Int), ready(Installer.Staged), installing }
    let item = NSMenuItem(title: "Check for Updates\u{2026}", action: #selector(next), keyEquivalent: "")
    private var step = Step.idle { didSet { show() } }
    private let busy: () -> Bool
    private var timer: Timer?
    init(busy: @escaping () -> Bool) { self.busy = busy; super.init(); if !Self.possible { item.action = nil } }

    // MARK: this build

    nonisolated static var mine: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0" }
    /// A stand-in for GitHub on this Mac, for tests. It comes with its own key and folder.
    nonisolated private static var test: (feed: Update.Feed, key: String, home: URL)? {
        let e = ProcessInfo.processInfo.environment
        guard let f = e["SLIPSTREAM_UPDATE_TEST_FEED"].flatMap(Update.Feed.init(loopback:)), let k = e["SLIPSTREAM_UPDATE_TEST_KEY"], let h = e["SLIPSTREAM_UPDATE_TEST_HOME"], h.hasPrefix("/") else { return nil }
        return (f, k, URL(fileURLWithPath: h))
    }
    nonisolated static var feed: Update.Feed? { test?.feed ?? (Bundle.main.infoDictionary?["SLUpdateRepo"] as? String).flatMap(Update.Feed.init(repo:)) }
    nonisolated static var key: Curve25519.Signing.PublicKey? { Update.key(test?.key ?? Bundle.main.infoDictionary?["SLUpdateKey"] as? String) }
    /// A build without a key could not verify anything, so it asks nothing.
    nonisolated static var possible: Bool { feed != nil && key != nil }
    nonisolated static var installer: Installer { Installer(home: test?.home ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Slipstream")) }
    nonisolated private static func look(_ from: String) async throws -> Update.Manifest? {
        guard let feed, let key else { throw UpdateError("This build has no update key, so it cannot update itself") }
        guard let v = Version(from) else { throw UpdateError("This build has no version number, so it cannot update itself") }
        return try await Update.check(v, feed: feed, key: key)
    }

    // MARK: in the app

    /// True when the app goes back to the version before and is about to close.
    func start() -> Bool {
        if let old = Self.installer.launched(Self.mine), ask("Go back to Slipstream \(old)?", "Version \(Self.mine) closed by itself each time since the update.", ["Go Back", "Keep \(Self.mine)"], safe: 1) == 0 {
            do { try Self.installer.goBack(Bundle.main.bundleURL); reopen(); return true } catch { tell("Could not go back", "\(error)") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { Self.installer.healthy(Self.mine) }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.daily() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.daily() }
        return false
    }
    /// Closed on purpose, so the new version works.
    func closing() { Self.installer.healthy(Self.mine) }
    private func daily() {
        guard case .idle = step, Self.possible, Update.due(daily: Settings.store.bool(forKey: "updateDaily"), last: Settings.store.object(forKey: "updateLast") as? Date) else { return }
        check(quietly: true)
    }
    private func show() {
        switch step {
        case .idle: item.title = "Check for Updates\u{2026}"
        case .checking: item.title = "Checking for Updates\u{2026}"
        case .found(let m): item.title = "Download Slipstream \(m.version)\u{2026}"
        case .loading(let m, let n): item.title = "Downloading Slipstream \(m.version)\u{2026} \(n)%"
        case .ready(let s): item.title = "Restart to Install Slipstream \(s.version)\u{2026}"
        case .installing: item.title = "Installing\u{2026}"
        }
        switch step { case .checking, .loading, .installing: item.action = nil; default: item.action = #selector(next) }
    }
    @objc func next() {
        switch step {
        case .idle: check(quietly: false)
        case .found(let m): offer(m)
        case .ready(let s): restart(s)
        default: break
        }
    }
    private func check(quietly: Bool) {
        step = .checking
        Task {
            do {
                let m = try await Self.look(Self.mine)
                Settings.store.set(Date(), forKey: "updateLast")
                guard let m else { step = .idle; if !quietly { tell("Slipstream is up to date", "You have version \(Self.mine).") }; return }
                step = .found(m)
                // The daily look only changes the menu. It never interrupts or downloads.
                if !quietly { offer(m) }
            } catch {
                // Counted as today's look, or a broken connection would be tried every hour.
                Settings.store.set(Date(), forKey: "updateLast"); step = .idle
                if !quietly { tell("Could not check for updates", "\(error)") }
            }
        }
    }
    private func offer(_ m: Update.Manifest) {
        guard ask("Slipstream \(m.version) is available. Download it?", "You have \(Self.mine). \(ByteCountFormatter.string(fromByteCount: Int64(m.size), countStyle: .file)) from GitHub. It is checked before anything is installed.", ["Download", "Later"]) == 0, let feed = Self.feed else { return }
        step = .loading(m, 0)
        Task {
            do {
                let zip = try await Update.download(m, feed: feed, into: Self.installer.folder) { n in Task { @MainActor [weak self] in if let self, case .loading(let m, let was) = self.step, n > was { self.step = .loading(m, n) } } }
                let s = try await Task.detached { try Self.installer.stage(zip, over: Bundle.main.bundleURL, version: m.version, team: m.team) }.value
                step = .ready(s); restart(s)
            } catch { step = .idle; Self.installer.clean(Bundle.main.bundleURL); tell("Could not update", "\(error)") }
        }
    }
    private func restart(_ s: Installer.Staged) {
        guard ask("Restart and install Slipstream \(s.version)?", ["It is downloaded and checked. Slipstream closes and opens again.", s.note].compactMap { $0 }.joined(separator: "\n\n"), ["Restart", "Later"], safe: 1) == 0 else { return }
        guard !busy() else { tell("Slipstream is working", "Let it finish or stop it first, then choose Restart in the menu again."); return }
        let app = Bundle.main.bundleURL
        guard !app.path.contains("/AppTranslocation/") else { tell("Move Slipstream first", "macOS is running it from a temporary copy. Put it in Applications, open it there and check again."); return }
        step = .installing
        do { try Self.installer.install(s, over: app); reopen() } catch { step = .idle; Self.installer.clean(app); tell("Could not update", "\(error)") }
    }
    /// Opens again once this one has gone, so the two never meet.
    private func reopen() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh", "\(getpid())", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
    private func tell(_ t: String, _ s: String) { _ = ask(t, s, ["OK"]) }
    /// Safe: the button Return and Space press. These windows can open by themselves, so a key meant for something else must not install anything.
    private func ask(_ title: String, _ text: String, _ buttons: [String], safe: Int? = nil) -> Int {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = title; a.informativeText = text
        buttons.forEach { a.addButton(withTitle: $0) }
        if let safe { a.buttons.forEach { $0.keyEquivalent = "" }; a.buttons[safe].keyEquivalent = "\r"; a.window.initialFirstResponder = a.buttons[safe] }
        return a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    // MARK: from Terminal

    /// The same steps without windows: whoever types it has said yes.
    nonisolated static func run(_ app: URL) async throws {
        let have = (NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String) ?? mine
        guard let m = try await look(have), let feed else { print("Up to date (\(have))"); return }
        print("Found \(m.version)")
        do {
            let s = try installer.stage(try await Update.download(m, feed: feed, into: installer.folder), over: app, version: m.version, team: m.team)
            try installer.install(s, over: app)
        } catch { installer.clean(app); throw error }
        print("Installed \(m.version). Open Slipstream again to use it")
    }
    /// For whoever publishes releases. The private half is written once, readable by them alone, and never shown.
    nonisolated static func newKey(_ path: String) throws -> String {
        let k = Curve25519.Signing.PrivateKey(), fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw ActionError("\(path) is already there or cannot be written. A key is never replaced") }
        try FileHandle(fileDescriptor: fd, closeOnDealloc: true).write(contentsOf: Data(k.rawRepresentation.base64EncodedString().utf8))
        return k.publicKey.rawRepresentation.base64EncodedString()
    }
    nonisolated static func sign(_ file: String, with path: String) throws {
        guard let raw = Data(base64Encoded: try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { throw ActionError("That is not an update key") }
        let d = try Data(contentsOf: URL(fileURLWithPath: file))
        try Data(k.signature(for: d).base64EncodedString().utf8).write(to: URL(fileURLWithPath: file + ".sig"))
        print(k.publicKey.rawRepresentation.base64EncodedString())
    }
}
