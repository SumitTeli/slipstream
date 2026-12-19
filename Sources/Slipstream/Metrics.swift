import Foundation
import SlipstreamCore

/// Local timings only: names and milliseconds, never what was said or seen.
enum Metrics {
    /// Runs against a fake server keep their logs apart, so the user's own log holds only what they did.
    static let file: URL = {
        let env = ProcessInfo.processInfo.environment
        if let d = env["SLIPSTREAM_LOG_DIR"], d.hasPrefix("/") { return URL(fileURLWithPath: d).appendingPathComponent("metrics.jsonl") }
        if env["SLIPSTREAM_TEST_PORT"] != nil { return FileManager.default.temporaryDirectory.appendingPathComponent("slipstream-test-logs/metrics.jsonl") }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Slipstream/metrics.jsonl")
    }()
    private static let queue = DispatchQueue(label: "slipstream.metrics", qos: .utility)

    static func log(_ name: String, since t: Double) {
        let ms = (now() - t) * 1000
        queue.async {
            let line = Data("{\"metric\":\"\(name)\",\"ms\":\(String(format: "%.2f", ms)),\"at\":\(Int(Date().timeIntervalSince1970))}\n".utf8)
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            LogRotation.rotateIfNeeded(file)
            if let h = try? FileHandle(forWritingTo: file) {
                _ = try? h.seekToEnd(); try? h.write(contentsOf: line); try? h.close()
            } else { try? line.write(to: file) }
        }
    }
    /// What happened and why it failed, kept on this Mac. Callers never pass speech or screen text.
    static func event(_ s: String) {
        let line = Data("\(Date().formatted(.iso8601)) \(s)\n".utf8)
        queue.async {
            let f = file.deletingLastPathComponent().appendingPathComponent("events.log")
            try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            LogRotation.rotateIfNeeded(f)
            if let h = try? FileHandle(forWritingTo: f) { _ = try? h.seekToEnd(); try? h.write(contentsOf: line); try? h.close() } else { try? line.write(to: f) }
        }
    }
    /// Only when the user turned it on: what was asked and what came of it.
    static func history(_ s: String) {
        guard Settings.history else { return }
        event("request: " + Secrets.scrub(s.replacingOccurrences(of: "\n", with: " ")))
    }
    static func flush() { queue.sync {} }
    static func load() -> [String: [Double]] {
        var out: [String: [Double]] = [:]
        for l in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n") {
            if let o = (try? JSONSerialization.jsonObject(with: Data(l.utf8))) as? [String: Any], let m = o["metric"] as? String, let v = o["ms"] as? Double {
                out[m, default: []].append(v)
            }
        }
        return out
    }
}
