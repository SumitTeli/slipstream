import Foundation
import SlipstreamCore

/// Reads several public pages at once, without the browser and without anyone's cookies.
enum Fetch {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 5; c.timeoutIntervalForResource = 7
        c.httpCookieStorage = nil; c.urlCache = nil
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", "Accept": "text/html,application/xhtml+xml"]
        return URLSession(configuration: c, delegate: Guard(), delegateQueue: nil)
    }()
    /// A public page may send the reader on to this Mac or the home network. Such a hop is not followed.
    private final class Guard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest) async -> URLRequest? {
            ProcessInfo.processInfo.environment["SLIPSTREAM_TEST_PORT"] != nil || q.url.flatMap { Page.mayFetch($0.absoluteString) } != nil ? q : nil
        }
    }
    static func pages(_ urls: [String], find: String?) async -> String {
        let room = 24_000 / max(1, urls.count)
        let got = await withTaskGroup(of: (Int, String).self) { g in
            for (i, u) in urls.enumerated() { g.addTask { (i, await page(u, find: find, limit: min(14_000, room))) } }
            var all: [(Int, String)] = []
            for await x in g { all.append(x) }
            return all.sorted { $0.0 < $1.0 }
        }
        return zip(urls, got).map { "## \($0)\n\($1.1)" }.joined(separator: "\n\n")
    }
    private static func page(_ raw: String, find: String?, limit: Int) async -> String {
        let local = ProcessInfo.processInfo.environment["SLIPSTREAM_TEST_PORT"] != nil
        guard let u = Page.mayFetch(raw) ?? (local ? URL(string: raw) : nil) else { return "(not a public web page)" }
        guard !Settings.isPrivate(app: nil, page: u.host()) else { return "(that site is set to private)" }
        do {
            let (d, r) = try await session.data(from: u)
            let code = (r as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { return "(answered \(code); open it in the browser)" }
            let lines = Page.lines(html: String(decoding: d.prefix(3_000_000), as: UTF8.self), base: r.url ?? u)
            guard lines.joined().count > 200 else { return "(needs the browser: open it with open_url)" }
            return Page.excerpt(lines, find: find, limit: limit)
        } catch { return "(did not load: open it in the browser)" }
    }
}
