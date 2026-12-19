import Foundation
import Security

// Whom to trust, checking twice, swapping in place with the old version kept, and offering the way back come from Freefall
// (app/Sources/FreefallCore/UpdateInstall.swift). MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.
// The zip instead of a disk image, and judging the new version by whether it stays open, are new.

public struct Signature: Equatable, Sendable {
    public var valid: Bool, team: String?, adhoc: Bool
    public init(valid: Bool, team: String? = nil, adhoc: Bool = false) { (self.valid, self.team, self.adhoc) = (valid, team, adhoc) }

    /// Apple's own chain, a Developer ID, and this team. A team read from a signature alone proves nothing: anyone can write one into a certificate.
    static func requirement(team: String) -> String? {
        guard team.wholeMatch(of: #/[A-Z0-9]{10}/#) != nil else { return nil }
        return "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"\(team)\""
    }
    /// With a team, valid only if Apple vouches for that team.
    public static func read(_ app: URL, team: String?) -> Signature {
        var code: SecStaticCode?, need: SecRequirement?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return Signature(valid: false) }
        if let team { guard let t = requirement(team: team), SecRequirementCreateWithString(t as CFString, [], &need) == errSecSuccess else { return Signature(valid: false) } }
        let ok = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), need) == errSecSuccess
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess, let d = info as? [String: Any] else { return Signature(valid: false) }
        let flags = (d[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        return Signature(valid: ok, team: d[kSecCodeInfoTeamIdentifier as String] as? String, adhoc: flags & SecCodeSignatureFlags.adhoc.rawValue != 0)
    }
}

public struct Installer: @unchecked Sendable {
    public struct Staged: Equatable, Sendable { public let app: URL, version: Version, team: String?, note: String? }
    struct State: Codable { var from: String, to: String, launches = 0, healthy = false }

    public static let adhocNote = "This build is not notarized by Apple. Its signed description and checksum were checked instead. macOS may ask again for Accessibility, Screen Recording and Microphone."
    public static let broken = "This copy of Slipstream was changed on disk, so it cannot update itself. Download it again from the releases page"
    static let patience = 3

    let home: URL, read: (URL, String?) -> Signature, unpack: (URL, URL) throws -> Void
    private var fm: FileManager { .default }
    /// Home holds the previous version and a note of what was installed over what.
    public init(home: URL, read: @escaping (URL, String?) -> Signature = { Signature.read($0, team: $1) }, unpack: @escaping (URL, URL) throws -> Void = Installer.unzip) { (self.home, self.read, self.unpack) = (home, read, unpack) }

    public var folder: URL { home.appendingPathComponent("Updates") }
    var previous: URL { home.appendingPathComponent("Slipstream-previous.app") }
    private var note: URL { home.appendingPathComponent("update-state.json") }
    static func staging(_ running: URL) -> URL { running.deletingLastPathComponent().appendingPathComponent(".Slipstream-update.app") }

    public static func unzip(_ zip: URL, to folder: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", zip.path, folder.path]
        p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { throw UpdateError("The download could not be opened") }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError("The download could not be opened") }
    }
    static func about(_ app: URL) -> (id: String?, version: Version?) {
        let d = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return (d?["CFBundleIdentifier"] as? String, (d?["CFBundleShortVersionString"] as? String).flatMap { Version($0) })
    }

    /// Returns what the user should know, or throws the reason it is refused.
    static func trust(running: Signature, new: Signature, promised: String?) throws -> String? {
        guard running.valid else { throw UpdateError(broken) }
        guard new.valid else { throw UpdateError("The new version's signature is broken, so it was not installed") }
        guard let team = running.team, !team.isEmpty, !running.adhoc else { return adhocNote }
        guard new.team == team, !new.adhoc else { throw UpdateError("The new version is signed by a different developer, so it was not installed") }
        guard promised == team else { throw UpdateError("The update's description names another developer, so it was not installed") }
        return nil
    }
    private func inspect(_ new: URL, over running: URL, _ version: Version, _ team: String?) throws -> String? {
        let n = Self.about(new), o = Self.about(running)
        guard let id = n.id, id == o.id else { throw UpdateError("The download is not Slipstream, so it was not installed") }
        guard n.version == version else { throw UpdateError("The download is not version \(version), so it was not installed") }
        guard let mine = o.version, version > mine else { throw UpdateError("That would go back to an older version, so it was not installed") }
        var r = read(running, nil)
        if let t = r.team, !r.adhoc, !read(running, t).valid { r.team = nil }
        guard let t = r.adhoc ? nil : r.team else { return try Self.trust(running: r, new: read(new, nil), promised: team) }
        var c = read(new, t)
        // Our team's name without Apple vouching for it is a forgery.
        if !c.valid { c = read(new, nil); if c.team == t { c.valid = false } }
        return try Self.trust(running: r, new: c, promised: team)
    }

    /// Put the new version beside the running one and check it there. The running one is not touched.
    public func stage(_ zip: URL, over running: URL, version: Version, team: String?) throws -> Staged {
        let open = folder.appendingPathComponent("open-\(UUID().uuidString.prefix(8))"), to = Self.staging(running)
        defer { try? fm.removeItem(at: open) }
        do {
            try fm.createDirectory(at: open, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.removeItem(at: to)
            try unpack(zip, open)
            let app = open.appendingPathComponent("Slipstream.app")
            // Does not follow a link, so a link is seen as one.
            guard (try? fm.attributesOfItem(atPath: app.path))?[.type] as? FileAttributeType == .typeDirectory else { throw UpdateError("The download has no Slipstream app in it, so nothing was installed") }
            try fm.copyItem(at: app, to: to)
            return Staged(app: to, version: version, team: team, note: try inspect(to, over: running, version, team))
        } catch {
            try? fm.removeItem(at: to)
            throw error as? UpdateError ?? UpdateError("Could not put the new version next to Slipstream: \(error.localizedDescription)")
        }
    }
    /// Swap in one step and keep the old version.
    public func install(_ s: Staged, over running: URL) throws {
        // It lay on disk while the user decided, so it is checked again.
        _ = try inspect(s.app, over: running, s.version, s.team)
        let from = Self.about(running).version, name = ".Slipstream-previous.app", aside = running.deletingLastPathComponent().appendingPathComponent(name)
        do {
            try fm.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.removeItem(at: aside)
            _ = try fm.replaceItemAt(running, withItemAt: s.app, backupItemName: name, options: .withoutDeletingBackupItem)
        } catch { throw UpdateError("Could not replace Slipstream: \(error.localizedDescription). Nothing was changed") }
        // The new version is in place. If the old one cannot be kept, only the way back is lost.
        try? fm.removeItem(at: previous)
        do { try fm.moveItem(at: aside, to: previous); try save(State(from: from.map { "\($0)" } ?? "", to: "\(s.version)")) } catch { try? fm.removeItem(at: note) }
        try? fm.removeItem(at: folder)
    }
    public func clean(_ running: URL) { try? fm.removeItem(at: folder); try? fm.removeItem(at: Self.staging(running)) }

    // MARK: the way back

    private func load() -> State? { (try? Data(contentsOf: note)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } }
    private func save(_ s: State) throws { try JSONEncoder().encode(s).write(to: note, options: .atomic) }
    /// Called first thing. The old version's number when the new one keeps closing by itself.
    public func launched(_ version: String) -> String? {
        guard var s = load(), s.to == version, !s.healthy else { return nil }
        s.launches += 1; try? save(s)
        return s.launches >= Self.patience && fm.fileExists(atPath: previous.path) ? s.from : nil
    }
    /// It stayed open, or the user closed it. Later trouble is not the update's.
    public func healthy(_ version: String) {
        guard var s = load(), s.to == version, !s.healthy else { return }
        s.healthy = true; try? save(s)
    }
    public func goBack(_ running: URL) throws {
        guard load() != nil, fm.fileExists(atPath: previous.path) else { throw UpdateError("The previous version is no longer on this Mac") }
        let to = Self.staging(running)
        do {
            try? fm.removeItem(at: to)
            try fm.copyItem(at: previous, to: to)
            _ = try fm.replaceItemAt(running, withItemAt: to)
        } catch { try? fm.removeItem(at: to); throw UpdateError("Could not go back: \(error.localizedDescription). Nothing was changed") }
        try? fm.removeItem(at: previous); try? fm.removeItem(at: note)
    }
}
