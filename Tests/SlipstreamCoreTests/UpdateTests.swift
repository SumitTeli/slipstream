import CryptoKit
import Foundation
import Testing
@testable import SlipstreamCore

// The cases follow Freefall's tests/test_update.py, UpdateCheckTests.swift and UpdateInstallTests.swift
// (MIT License, Copyright (c) 2026 Freefall contributors). See THIRD_PARTY.md.
@Suite struct UpdateTests {
    static let sum = String(repeating: "a", count: 64)
    static func manifest(_ change: (inout [String: Any]) -> Void = { _ in }, asset: (inout [String: Any]) -> Void = { _ in }) -> Data {
        var a: [String: Any] = ["name": "Slipstream-0.3.0.zip", "sha256": sum, "size": 123, "team_id": NSNull()]
        asset(&a)
        var o: [String: Any] = ["schema": 1, "version": "0.3.0", "tag": "v0.3.0", "published": "2026-01-01T00:00:00Z", "assets": ["macos-arm64": a]]
        change(&o)
        return try! JSONSerialization.data(withJSONObject: o)
    }
    @Test func versions() {
        #expect(Version("0.10.0")! > Version("0.9.9")! && Version("1.0.0")! > Version("0.99.99")! && Version("0.2.1")! > Version("0.2.0")! && Version("0.2.0")! == Version("0.2.0")!)
        for bad in ["0.2", "v0.2.0", "0.2.0-rc1", "01.2.3", "", "1.2.3.4", "a.b.c", "1..3", "1234567.0.0", "1.2.3\n", " 1.2.3", "\u{0661}.2.3"] { #expect(Version(bad) == nil, "\(bad)") }
        #expect(Version(tag: "v1.2.3") != nil && Version(tag: "1.2.3") == nil)
    }
    @Test func theNewestFinishedReleaseIsPicked() {
        func r(_ tag: String, draft: Bool = false, pre: Bool = false, files: [String] = [Update.manifestName, Update.signatureName]) -> [String: Any] { ["tag_name": tag, "draft": draft, "prerelease": pre, "assets": files.map { ["name": $0] }] }
        func pick(_ a: [[String: Any]]) -> String? { Update.pick(a, newerThan: Version("0.2.0")!) }
        #expect(pick([r("v0.2.1"), r("v0.10.0"), r("v0.9.0"), r("nightly"), r("v9")]) == "v0.10.0")
        #expect(pick([r("v0.3.0", draft: true), r("v0.3.0", pre: true), r("v0.2.0"), r("v0.1.9"), r("v0.4.0", files: [Update.manifestName])]) == nil)
        #expect(pick([["tag_name": "v1.0.0"]]) == nil && Update.pick("junk", newerThan: Version("0.2.0")!) == nil && Update.pick(nil, newerThan: Version("0.2.0")!) == nil)
    }
    @Test func theDescriptionIsStrict() throws {
        let m = try Update.parse(Self.manifest())
        #expect("\(m.version)" == "0.3.0" && m.size == 123 && m.team == nil && m.sha256 == Self.sum)
        #expect(try Update.parse(Self.manifest(asset: { $0["team_id"] = "ABCDE12345" })).team == "ABCDE12345")
        let bad: [Data] = [Data(), Data("x".utf8), Data("[]".utf8),
            Self.manifest({ $0["extra"] = 1 }), Self.manifest({ $0["schema"] = 2 }), Self.manifest({ $0["schema"] = true }), Self.manifest({ $0["version"] = "0.3" }), Self.manifest({ $0["tag"] = "v9.9.9" }), Self.manifest({ $0["assets"] = [:] as [String: Any] }), Self.manifest({ $0["published"] = 4 }),
            Self.manifest(asset: { $0["name"] = "../x" }), Self.manifest(asset: { $0["name"] = "a/b" }), Self.manifest(asset: { $0["name"] = "a..b" }), Self.manifest(asset: { $0["sha256"] = "AB" }), Self.manifest(asset: { $0["size"] = 0 }), Self.manifest(asset: { $0["size"] = true }), Self.manifest(asset: { $0["size"] = 1.5 }),
            Self.manifest(asset: { $0["size"] = 400_000_000 }), Self.manifest(asset: { $0["team_id"] = "abc" }), Self.manifest(asset: { $0["team_id"] = 4 }), Self.manifest(asset: { $0["url"] = "https://x" }), Self.manifest(asset: { $0["team_id"] = nil })]
        for (i, b) in bad.enumerated() { #expect(throws: UpdateError.self, "case \(i)") { try Update.parse(b) } }
    }
    @Test func onlyOurKeyCounts() throws {
        let k = Curve25519.Signing.PrivateKey(), d = Self.manifest(), s = try Data(k.signature(for: d).base64EncodedString().utf8)
        try Update.verify(d, signature: s + Data("\n".utf8), key: k.publicKey)
        #expect(throws: UpdateError.self) { try Update.verify(d + Data(" ".utf8), signature: s, key: k.publicKey) }
        #expect(throws: UpdateError.self) { try Update.verify(d, signature: s, key: Curve25519.Signing.PrivateKey().publicKey) }
        for junk in ["", "junk", "YWJj"] { #expect(throws: UpdateError.self) { try Update.verify(d, signature: Data(junk.utf8), key: k.publicKey) } }
        #expect(Update.key(nil) == nil && Update.key("") == nil && Update.key("YWJj") == nil && Update.key(k.publicKey.rawRepresentation.base64EncodedString()) != nil)
    }
    @Test func onlyGitHubAnswers() {
        let f = Update.Feed(repo: "o/app")!
        for ok in ["https://api.github.com/x", "https://github.com/o/app", "https://release-assets.githubusercontent.com/a?b=c", "https://objects.githubusercontent.com/a"] { #expect(f.allows(URL(string: ok)), "\(ok)") }
        for bad in ["http://github.com/x", "https://github.com.evil.example/x", "https://evil.example/github.com", "https://u:p@github.com/x", "https://github.com@evil.example/", "https://github.com:8443/x", "file:///etc/passwd", "https://raw.githubusercontent.com/x"] { #expect(!f.allows(URL(string: bad)), "\(bad)") }
        for bad in ["", "o", "o/a/b", "o/../x", "o/a?b", "o /a", "https://github.com/o/a"] { #expect(Update.Feed(repo: bad) == nil, "\(bad)") }
        for bad in ["https://127.0.0.1:80", "http://example.com:80", "http://127.0.0.1", "http://localhost.evil.example:1", "http://127.0.0.1:80/x"] { #expect(Update.Feed(loopback: bad) == nil, "\(bad)") }
    }
    @Test func theDailyLookIsOptional() {
        let now = Date()
        #expect(!Update.due(daily: false, last: nil, now: now) && !Update.due(daily: false, last: now.addingTimeInterval(-9e6), now: now))
        #expect(Update.due(daily: true, last: nil, now: now) && Update.due(daily: true, last: now.addingTimeInterval(-86_400), now: now) && Update.due(daily: true, last: now.addingTimeInterval(3600), now: now))
        #expect(!Update.due(daily: true, last: now.addingTimeInterval(-3600), now: now))
    }
}

/// Tiny apps in a temporary folder, never in Applications. What a signature says is read from a file inside each one.
@Suite final class InstallerTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("update-\(UUID().uuidString)"), fm = FileManager.default
    var apps: URL { root.appendingPathComponent("Applications") }
    var running: URL { apps.appendingPathComponent("Slipstream.app") }
    lazy var i = Installer(home: root.appendingPathComponent("home"), read: Self.read, unpack: { from, to in for f in try FileManager.default.contentsOfDirectory(atPath: from.path) { try FileManager.default.copyItem(at: from.appendingPathComponent(f), to: to.appendingPathComponent(f)) } })
    let new = Version("0.3.0")!, team = "ABCDE12345"
    init() throws { try fm.createDirectory(at: apps, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    /// "apple TEAM": Apple vouches. "self TEAM": anyone's certificate with that name. "changed TEAM": altered after signing. "adhoc". Anything else is broken.
    static func read(_ app: URL, _ team: String?) -> Signature {
        let p = ((try? String(contentsOf: app.appendingPathComponent("Contents/sig"), encoding: .utf8)) ?? "").split(separator: " ").map(String.init)
        switch p.first {
        case "adhoc": return Signature(valid: team == nil, adhoc: true)
        case "apple": return Signature(valid: team == nil || team == p[1], team: p[1])
        case "self": return Signature(valid: team == nil, team: p[1])
        case "changed": return Signature(valid: false, team: p[1])
        default: return Signature(valid: false)
        }
    }
    @discardableResult func app(_ at: URL, _ version: String, _ sig: String, id: String = "dev.slipstream.app") throws -> URL {
        try fm.createDirectory(at: at.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Slipstream", "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: at.appendingPathComponent("Contents/Info.plist"))
        try "#!/bin/sh\necho \(version)\n".write(to: at.appendingPathComponent("Contents/MacOS/Slipstream"), atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: at.appendingPathComponent("Contents/MacOS/Slipstream").path)
        try sig.write(to: at.appendingPathComponent("Contents/sig"), atomically: true, encoding: .utf8)
        return at
    }
    func zip(_ version: String, _ sig: String, id: String = "dev.slipstream.app") throws -> URL {
        let d = root.appendingPathComponent("zip-\(UUID().uuidString)"); try app(d.appendingPathComponent("Slipstream.app"), version, sig, id: id); return d
    }
    var version: String { Installer.about(running).version.map { "\($0)" } ?? "none" }
    var alone: Bool { (try? fm.contentsOfDirectory(atPath: apps.path)) == ["Slipstream.app"] }
    func refused(_ z: URL, version v: String = "0.3.0", team: String? = nil, why words: String) {
        do { _ = try i.stage(z, over: running, version: Version(v)!, team: team); Issue.record("accepted: \(words)") } catch { #expect("\(error)".contains(words), "\(error)") }
        #expect(version == "0.2.0" && alone, "left as it was: \(words)")
    }

    @Test func swapThenBack() throws {
        try app(running, "0.2.0", "adhoc")
        let s = try i.stage(zip("0.3.0", "adhoc"), over: running, version: new, team: nil)
        #expect(version == "0.2.0" && s.note == Installer.adhocNote, "staging changes nothing")
        try i.install(s, over: running)
        #expect(version == "0.3.0" && alone)
        #expect(i.launched("0.3.0") == nil && i.launched("0.3.0") == nil && i.launched("0.3.0") == "0.2.0", "offered the third time it did not stay open")
        try i.goBack(running)
        #expect(version == "0.2.0" && alone && i.launched("0.2.0") == nil)
        #expect(throws: UpdateError.self) { try i.goBack(running) }
    }
    @Test func aVersionThatStaysOpenIsKept() throws {
        try app(running, "0.2.0", "adhoc")
        try i.install(i.stage(zip("0.3.0", "adhoc"), over: running, version: new, team: nil), over: running)
        _ = i.launched("0.3.0"); i.healthy("0.3.0")
        for _ in 0..<5 { #expect(i.launched("0.3.0") == nil) }
        #expect(i.launched("9.9.9") == nil)
    }
    @Test func refusalsLeaveTheAppAlone() throws {
        try app(running, "0.2.0", "adhoc")
        refused(try zip("0.3.0", "junk"), why: "signature is broken")
        refused(try zip("0.3.0", "adhoc", id: "com.evil.app"), why: "not Slipstream")
        refused(try zip("0.2.5", "adhoc"), why: "not version 0.3.0")
        refused(try zip("0.1.0", "adhoc"), version: "0.1.0", why: "older version")
        refused(try zip("0.2.0", "adhoc"), version: "0.2.0", why: "older version")
        let empty = root.appendingPathComponent("empty"); try fm.createDirectory(at: empty, withIntermediateDirectories: true)
        refused(empty, why: "no Slipstream app")
        let link = root.appendingPathComponent("link"); try fm.createDirectory(at: link, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: link.appendingPathComponent("Slipstream.app"), withDestinationURL: try app(root.appendingPathComponent("else/Slipstream.app"), "0.3.0", "adhoc"))
        refused(link, why: "no Slipstream app")
        #expect((try? fm.contentsOfDirectory(atPath: i.folder.path))?.isEmpty != false, "nothing left open")
    }
    @Test func aDeveloperIDAcceptsOnlyItself() throws {
        try app(running, "0.2.0", "apple \(team)")
        refused(try zip("0.3.0", "apple ZZZZZ99999"), team: team, why: "different developer")
        refused(try zip("0.3.0", "adhoc"), team: team, why: "different developer")
        refused(try zip("0.3.0", "self \(team)"), team: team, why: "signature is broken")
        refused(try zip("0.3.0", "apple \(team)"), team: nil, why: "another developer")
        refused(try zip("0.3.0", "apple \(team)"), team: "ZZZZZ99999", why: "another developer")
        #expect(try i.stage(zip("0.3.0", "apple \(team)"), over: running, version: new, team: team).note == nil)
    }
    @Test func aChangedInstallTrustsNothing() throws {
        try app(running, "0.2.0", "changed \(team)")
        refused(try zip("0.3.0", "adhoc"), team: team, why: "changed on disk"); refused(try zip("0.3.0", "apple \(team)"), team: team, why: "changed on disk")
    }
    @Test func aChangeWhileWaitingIsSeen() throws {
        try app(running, "0.2.0", "adhoc")
        let s = try i.stage(zip("0.3.0", "adhoc"), over: running, version: new, team: nil)
        try "junk".write(to: s.app.appendingPathComponent("Contents/sig"), atomically: true, encoding: .utf8)
        #expect(throws: UpdateError.self) { try i.install(s, over: running) }
        #expect(version == "0.2.0")
        i.clean(running); #expect(alone)
    }
    @Test func realSignaturesAreRead() throws {
        let a = try app(apps.appendingPathComponent("Signed.app"), "0.3.0", "x")
        try fm.removeItem(at: a.appendingPathComponent("Contents/sig"))
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign"); p.arguments = ["--force", "--sign", "-", a.path]; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); try #require(p.terminationStatus == 0)
        let s = Signature.read(a, team: nil)
        #expect(s.valid && s.adhoc && s.team == nil && !Signature.read(a, team: team).valid && !Signature.read(a, team: "bad\" or true").valid)
        try "changed".write(to: a.appendingPathComponent("Contents/MacOS/Slipstream"), atomically: true, encoding: .utf8)
        #expect(!Signature.read(a, team: nil).valid && !Signature.read(root.appendingPathComponent("none.app"), team: nil).valid)
        var r: SecRequirement?
        #expect(SecRequirementCreateWithString(Signature.requirement(team: team)! as CFString, [], &r) == errSecSuccess)
        for bad in ["", "abcde12345", "ABCDE1234", "ABCDE123456", "ABCDE\"1234", "ABCDE 1234"] { #expect(Signature.requirement(team: bad) == nil) }
    }
}
