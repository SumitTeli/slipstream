import Foundation
import SlipstreamCore

/// Real moments the watch judged, kept on this Mac only when the user turns it on, so a new prompt or model
/// can be tried on them again and compared before anyone meets it live.
/// Turn on: defaults write dev.slipstream.app keepReplays -bool true
enum Replay {
    struct Case: Codable {
        var instruction: String
        var said: String? = nil, news: String? = nil
        var notes, labels, heard, text: String
        var earlier, decided: [String]
    }
    static var on: Bool { Settings.store.bool(forKey: "keepReplays") }
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Slipstream/replays")
    }
    static func keep(_ c: Case, picture: Data) {
        guard on else { return }
        let dir = folder.appendingPathComponent(String(format: "%.3f", Date().timeIntervalSince1970))
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let json = try? JSONEncoder().encode(c) else { return }
        try? json.write(to: dir.appendingPathComponent("case.json"))
        try? picture.write(to: dir.appendingPathComponent("screen.jpg"))
    }
    /// Asks the judge again for every kept case (or those under `path`) and prints what it decided then and now.
    static func run(_ path: String?) async throws {
        guard let key = Settings.apiKey() else { throw ActionError("No API key saved") }
        let root = path.map { URL(fileURLWithPath: $0) } ?? folder
        let dirs = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [root])
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("case.json").path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !dirs.isEmpty else { print("No kept cases in \(root.path)"); return }
        let claude = Claude()
        for d in dirs {
            guard let c = try? JSONDecoder().decode(Case.self, from: Data(contentsOf: d.appendingPathComponent("case.json"))),
                  let shot = try? Data(contentsOf: d.appendingPathComponent("screen.jpg")) else { continue }
            let t = now()
            let lines = (try? await claude.judge(c.instruction, said: c.said ?? "", notes: c.notes, labels: c.labels, earlier: c.earlier, heard: c.heard, text: c.text, news: c.news ?? "", picture: shot, key: key)) ?? ["(failed)"]
            print("== \(d.lastPathComponent)  \(c.instruction.prefix(70))")
            print("   earlier: \(c.earlier.suffix(2).joined(separator: " // ").prefix(160))")
            print("   then: \(c.decided.filter { !$0.hasPrefix("see") && !$0.hasPrefix("why") }.joined(separator: " / "))")
            print("   now:  \(lines.filter { !$0.hasPrefix("see") && !$0.hasPrefix("why") }.joined(separator: " / "))  (\(String(format: "%.1f", now() - t)) s)")
            print("   why:  \(lines.first { $0.hasPrefix("why") }?.prefix(200) ?? "")")
        }
    }
}
