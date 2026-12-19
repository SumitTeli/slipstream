import Foundation

// Adapted from Freefall (MIT License, Copyright (c) 2026 Freefall contributors): the search, the day groups and the
// choice of what to show when a search hides the selection (HistoryView), and old files still loading (TaskBook). See THIRD_PARTY.md.

/// One past request, as the History window shows it.
public struct JournalEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        case worked, failed, stopped
        public var words: String { self == .worked ? "Worked" : self == .failed ? "Failed" : "Stopped" }
    }
    public var id: String
    public var asked: String
    public var answer: String
    public var started: Date
    public var seconds: Double
    public var outcome: Outcome
    public init(id: String = UUID().uuidString, asked: String, answer: String, started: Date, seconds: Double, outcome: Outcome) {
        self.id = id; self.asked = asked; self.answer = answer; self.started = started; self.seconds = seconds; self.outcome = outcome
    }
    /// Older or hand-edited files may lack fields: keep what can be read.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        asked = try c.decode(String.self, forKey: .asked)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        answer = (try? c.decode(String.self, forKey: .answer)) ?? ""
        started = (try? c.decode(Date.self, forKey: .started)) ?? Date(timeIntervalSince1970: 0)
        seconds = (try? c.decode(Double.self, forKey: .seconds)) ?? 0
        outcome = (try? c.decode(Outcome.self, forKey: .outcome)) ?? .failed
    }
    private enum Keys: String, CodingKey { case id, asked, answer, started, seconds, outcome }
}

/// The list of past requests: what is kept, how it is searched and grouped, and the file it lives in.
public enum Journal {
    public static let cap = 200
    static let askedLimit = 600, answerLimit = 4000

    /// What would be stored for a request, or nil when it must not be: empty, or talking about a password or key.
    /// Key-shaped words are removed from the answer too.
    public static func entry(asked: String, answer: String, started: Date, seconds: Double, outcome: JournalEntry.Outcome, id: String = UUID().uuidString) -> JournalEntry? {
        func flat(_ s: String) -> String { s.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        let q = flat(asked)
        guard !q.isEmpty, !Secrets.mentions(q) else { return nil }
        return JournalEntry(id: id, asked: String(Secrets.scrub(q).prefix(askedLimit)), answer: String(Secrets.scrub(answer.trimmingCharacters(in: .whitespacesAndNewlines)).prefix(answerLimit)),
                            started: started, seconds: max(0, seconds.isFinite ? seconds : 0), outcome: outcome)
    }
    /// Newest first, at most `cap`; the oldest fall off.
    public static func adding(_ e: JournalEntry, to list: [JournalEntry], cap: Int = Journal.cap) -> [JournalEntry] {
        Array(([e] + list.filter { $0.id != e.id }).sorted { $0.started > $1.started }.prefix(cap))
    }
    public static func removing(_ id: String, from list: [JournalEntry]) -> [JournalEntry] { list.filter { $0.id != id } }

    /// Every word typed must appear in the request or the answer; case and accents do not matter.
    public static func filter(_ list: [JournalEntry], matching query: String) -> [JournalEntry] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return list }
        return list.filter { e in
            let hay = e.asked + " " + e.answer
            return words.allSatisfy { hay.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
    public static func groups(_ list: [JournalEntry], now: Date = Date(), calendar: Calendar = .current) -> [(title: String, items: [JournalEntry])] {
        var today: [JournalEntry] = [], yesterday: [JournalEntry] = [], earlier: [JournalEntry] = []
        for e in list {
            if calendar.isDate(e.started, inSameDayAs: now) { today.append(e) }
            else if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(e.started, inSameDayAs: y) { yesterday.append(e) }
            else { earlier.append(e) }
        }
        return [("Today", today), ("Yesterday", yesterday), ("Earlier", earlier)].filter { !$0.1.isEmpty }
    }
    /// What the right-hand side shows: the selection if a search has not hidden it, else the first one left.
    public static func shown(from list: [JournalEntry], matching query: String, selection: String?) -> JournalEntry? {
        let visible = filter(list, matching: query)
        return visible.first { $0.id == selection } ?? visible.first
    }
    public static func duration(_ s: Double) -> String {
        if s < 1 { return "under a second" }
        if s < 60 { return "\(Int(s.rounded())) s" }
        let m = Int(s / 60), r = Int(s.rounded()) - m * 60
        return r == 0 ? "\(m) min" : "\(m) min \(r) s"
    }

    // The file: one JSON object with a version, owner only. A damaged entry is skipped, a damaged file is left alone.
    private struct Lossy: Decodable { let value: JournalEntry?; init(from d: Decoder) throws { value = try? JournalEntry(from: d) } }
    private struct File: Decodable { let entries: [Lossy] }
    public static func decode(_ data: Data?) -> [JournalEntry] {
        guard let data else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let lossy = (try? dec.decode(File.self, from: data).entries) ?? (try? dec.decode([Lossy].self, from: data)) ?? []
        return Array(lossy.compactMap(\.value).sorted { $0.started > $1.started }.prefix(cap))
    }
    public static func encode(_ list: [JournalEntry]) -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        enc.outputFormatting = [.sortedKeys]
        struct Out: Encodable { var version = 1; var entries: [JournalEntry] }
        return (try? enc.encode(Out(entries: list))) ?? Data()
    }
    public static func load(_ url: URL) -> [JournalEntry] { decode(try? Data(contentsOf: url)) }
    public static func save(_ list: [JournalEntry], to url: URL) {
        let fm = FileManager.default
        if list.isEmpty { try? fm.removeItem(at: url); return }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".history-\(UUID().uuidString).tmp")
        guard (try? encode(list).write(to: tmp, options: .atomic)) != nil else { return }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
        _ = try? fm.replaceItemAt(url, withItemAt: tmp)
        try? fm.removeItem(at: tmp)
    }
}
