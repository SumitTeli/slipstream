import CryptoKit
import Foundation

// The order of the checks, the manifest's strict shape, the hosts, the limits and the decision table come from Freefall
// (src/freefall/update.py, app/Sources/FreefallCore/UpdateCheck.swift). MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.

public struct UpdateError: Error, CustomStringConvertible, Equatable {
    public let description: String
    public init(_ s: String) { description = s }
}

public struct Version: Comparable, Sendable, CustomStringConvertible {
    let n: [Int]
    /// Exactly 1.2.3. Anything else is not a version.
    public init?(_ s: String) {
        guard s.wholeMatch(of: #/(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})/#) != nil else { return nil }
        n = s.split(separator: ".").compactMap { Int($0) }
    }
    public init?(tag: String) { guard tag.hasPrefix("v") else { return nil }; self.init(String(tag.dropFirst())) }
    public static func < (a: Version, b: Version) -> Bool { a.n.lexicographicallyPrecedes(b.n) }
    public var description: String { n.map(String.init).joined(separator: ".") }
}

/// Looks for a newer version and fetches it. Nothing is trusted before its signature is checked, and nothing is asked until the user clicks or turns the daily check on.
public enum Update {
    public static let manifestName = "slipstream-update.json", signatureName = manifestName + ".sig", platform = "macos-arm64"
    static let most = 300_000_000

    // MARK: where from

    public struct Feed: Sendable {
        public let repo: String, api: String, web: String, scheme: String, hosts: Set<String>
        public var page: URL? { URL(string: "\(web)/\(repo)/releases") }
        /// Only an owner and a name, as they stand in a GitHub address.
        public init?(repo: String) {
            guard repo.wholeMatch(of: #/[A-Za-z0-9-]{1,39}/[A-Za-z0-9._-]{1,100}/#) != nil, !repo.contains("..") else { return nil }
            (self.repo, api, web, scheme) = (repo, "https://api.github.com", "https://github.com", "https")
            hosts = ["api.github.com", "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"]
        }
        /// A stand-in for GitHub on this Mac, for tests. No other address is taken.
        public init?(loopback: String) {
            guard let u = URLComponents(string: loopback), u.scheme == "http", u.host == "127.0.0.1", let p = u.port, u.path.isEmpty, u.user == nil else { return nil }
            (repo, api, web, scheme, hosts) = ("o/app", "http://127.0.0.1:\(p)/api", "http://127.0.0.1:\(p)", "http", ["127.0.0.1:\(p)"])
        }
        public func allows(_ url: URL?) -> Bool {
            guard let url, let c = URLComponents(url: url, resolvingAgainstBaseURL: true), let h = c.host?.lowercased(), c.user == nil, c.password == nil else { return false }
            return c.scheme == scheme && hosts.contains(c.port.map { "\(h):\($0)" } ?? h)
        }
        func file(_ tag: String, _ name: String) -> URL? { URL(string: "\(web)/\(repo)/releases/download/\(tag)/\(name)") }
    }

    // MARK: what it says

    public struct Manifest: Equatable, Sendable {
        public let version: Version, tag: String, file: String, sha256: String, size: Int, team: String?
    }
    /// Exactly the shape the release script writes. An unknown field means a format this version does not understand.
    public static func parse(_ raw: Data) throws -> Manifest {
        func bad(_ w: String) -> UpdateError { UpdateError("The update's description is not valid (\(w)), so it was refused") }
        guard let o = try? JSONSerialization.jsonObject(with: raw) as? [String: Any], Set(o.keys) == ["schema", "version", "tag", "published", "assets"] else { throw bad("fields") }
        guard let s = o["schema"] as? NSNumber, CFGetTypeID(s) != CFBooleanGetTypeID(), s == 1 else { throw bad("schema") }
        guard let v = (o["version"] as? String).flatMap({ Version($0) }), let tag = o["tag"] as? String, tag == "v\(v)" else { throw bad("version") }
        guard o["published"] is String, let all = o["assets"] as? [String: Any] else { throw bad("files") }
        guard let found = all[platform] else { throw UpdateError("Version \(v) has no build for this Mac yet") }
        guard let a = found as? [String: Any], Set(a.keys) == ["name", "sha256", "size", "team_id"] else { throw bad("files") }
        guard let name = a["name"] as? String, name.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._-]{0,127}/#) != nil, !name.contains("..") else { throw bad("name") }
        guard let sum = a["sha256"] as? String, sum.wholeMatch(of: #/[0-9a-f]{64}/#) != nil else { throw bad("sum") }
        guard let size = a["size"] as? NSNumber, CFGetTypeID(size) != CFBooleanGetTypeID(), size.doubleValue == size.doubleValue.rounded(), (1...most).contains(size.intValue) else { throw bad("size") }
        let team = a["team_id"] as? String
        guard a["team_id"] is NSNull || team?.wholeMatch(of: #/[A-Z0-9]{10}/#) != nil else { throw bad("team") }
        return Manifest(version: v, tag: tag, file: name, sha256: sum, size: size.intValue, team: team)
    }
    public static func key(_ base64: String?) -> Curve25519.Signing.PublicKey? {
        Data(base64Encoded: (base64 ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
    }
    public static func verify(_ manifest: Data, signature: Data, key: Curve25519.Signing.PublicKey) throws {
        guard let s = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), s.count == 64 else { throw UpdateError("The update's signature is not readable, so it was refused") }
        guard key.isValidSignature(s, for: manifest) else { throw UpdateError("The update is not signed by Slipstream's key, so it was refused") }
    }
    /// The newest finished release that is newer than this one and carries both files. Never the same or an older one.
    public static func pick(_ releases: Any?, newerThan mine: Version) -> String? {
        var best: (String, Version)?
        for r in releases as? [Any] ?? [] {
            guard let r = r as? [String: Any], r["draft"] as? Bool == false, r["prerelease"] as? Bool == false, let tag = r["tag_name"] as? String, let v = Version(tag: tag), v > best?.1 ?? mine else { continue }
            let names = Set((r["assets"] as? [Any] ?? []).compactMap { ($0 as? [String: Any])?["name"] as? String })
            if names.isSuperset(of: [manifestName, signatureName]) { best = (tag, v) }
        }
        return best?.0
    }

    // MARK: when

    /// At most once a day, and only if the user asked for that. A clock set back does not stop it.
    public static func due(daily: Bool, last: Date?, now: Date = Date()) -> Bool {
        guard daily else { return false }
        guard let last else { return true }
        return last > now || now.timeIntervalSince(last) >= 86_400
    }

    // MARK: asking

    /// Nil when this is the newest. The manifest is read only after its signature held.
    public static func check(_ mine: Version, feed: Feed, key: Curve25519.Signing.PublicKey) async throws -> Manifest? {
        let list = try await fetch(URL(string: "\(feed.api)/repos/\(feed.repo)/releases?per_page=20"), feed, cap: 4_000_000, accept: "application/vnd.github+json")
        guard let releases = try? JSONSerialization.jsonObject(with: list) as? [Any] else { throw UpdateError("GitHub's answer could not be read. Try again later") }
        guard let tag = pick(releases, newerThan: mine) else { return nil }
        let raw = try await fetch(feed.file(tag, manifestName), feed, cap: 64_000), sig = try await fetch(feed.file(tag, signatureName), feed, cap: 1_000)
        try verify(raw, signature: sig, key: key)
        let m = try parse(raw)
        // A signed but older description put under a newer name must not bring an old version back.
        guard m.tag == tag, m.version > mine else { throw UpdateError("The update's description does not match its release, so it was refused") }
        return m
    }
    /// Saved only if it is exactly what the signed description promised.
    public static func download(_ m: Manifest, feed: Feed, into folder: URL, progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> URL {
        let data = try await fetch(feed.file(m.tag, m.file), feed, cap: m.size, timeout: 60) { progress(min(100, $0 * 100 / m.size)) }
        guard data.count == m.size else { throw UpdateError("The download was cut short. Try again") }
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == m.sha256 else { throw UpdateError("The download is not the file that was signed, so it was deleted") }
        let to = folder.appendingPathComponent("update.zip")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try data.write(to: to, options: .atomic)
        } catch { throw UpdateError("Could not save the update: \(error.localizedDescription)") }
        return to
    }

    /// Follows redirects only to GitHub's own addresses.
    private final class Guide: NSObject, URLSessionTaskDelegate {
        let feed: Feed
        init(_ f: Feed) { feed = f }
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest) async -> URLRequest? { feed.allows(q.url) ? q : nil }
    }
    /// One plain GET: no cookies, no sign-in, nothing about the user or this Mac.
    static func fetch(_ url: URL?, _ feed: Feed, cap: Int, accept: String = "application/octet-stream", timeout: Double = 10, progress: (Int) -> Void = { _ in }) async throws -> Data {
        guard let url, feed.allows(url) else { throw UpdateError("Updates come only from GitHub over a secure connection") }
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieStorage = nil; c.urlCredentialStorage = nil; c.urlCache = nil; c.timeoutIntervalForRequest = timeout
        let session = URLSession(configuration: c); defer { session.invalidateAndCancel() }
        var q = URLRequest(url: url)
        q.setValue(accept, forHTTPHeaderField: "Accept"); q.setValue("Slipstream", forHTTPHeaderField: "User-Agent"); q.setValue("en", forHTTPHeaderField: "Accept-Language")
        do {
            let (bytes, response) = try await session.bytes(for: q, delegate: Guide(feed))
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: break
            case 300..<400: throw UpdateError("GitHub pointed to another site for the update, so it was refused")
            case 404: throw UpdateError("No release was found on GitHub")
            case 403, 429: throw UpdateError("GitHub is limiting requests right now. Try again in an hour")
            case let n: throw UpdateError("GitHub answered \(n). Try again later")
            }
            guard response.expectedContentLength <= Int64(cap) else { throw UpdateError("A file from GitHub was larger than promised, so it was refused") }
            var out = Data(), part = [UInt8](); part.reserveCapacity(65_536)
            for try await b in bytes {
                part.append(b)
                if part.count == 65_536 { out.append(contentsOf: part); part.removeAll(keepingCapacity: true); progress(out.count) }
                if out.count + part.count > cap { throw UpdateError("A file from GitHub was larger than promised, so it was refused") }
            }
            out.append(contentsOf: part); progress(out.count)
            return out
        } catch let e as UpdateError { throw e } catch {
            if Task.isCancelled { throw CancellationError() }
            throw UpdateError((error as? URLError)?.code == .timedOut ? "GitHub did not answer in time. Check your connection and try again" : "Could not reach GitHub. Check your connection and try again")
        }
    }
}
