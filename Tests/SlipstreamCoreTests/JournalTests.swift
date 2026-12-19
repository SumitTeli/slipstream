import Foundation
import Testing
@testable import SlipstreamCore

// Shapes of the tests follow Freefall's HistoryViewTests and TaskBookTests (MIT License, Copyright (c) 2026 Freefall contributors). See THIRD_PARTY.md.
@Suite struct JournalTests {
    let day = Date(timeIntervalSince1970: 1_800_000_000)
    func e(_ asked: String, _ answer: String = "Done", at: Double = 0, id: String? = nil, _ o: JournalEntry.Outcome = .worked) -> JournalEntry {
        Journal.entry(asked: asked, answer: answer, started: day.addingTimeInterval(at), seconds: 2, outcome: o, id: id ?? asked)!
    }
    func tmp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("slipstream-test-\(UUID().uuidString)/history.json") }

    @Test func searchIgnoresASelectionItHides() {
        let shopping = e("Shopping"), notes = e("Draft notes")
        #expect(Journal.shown(from: [shopping, notes], matching: "NOTES", selection: shopping.id)?.id == notes.id)
        #expect(Journal.shown(from: [shopping], matching: "notes", selection: shopping.id) == nil)
        #expect(Journal.shown(from: [shopping, notes], matching: "", selection: shopping.id)?.id == shopping.id)
    }
    @Test func searchLooksInTheAnswerToo_everyWordMustMatch_accentsAndCaseDoNotMatter() {
        let a = e("open the weather", "Pune is 31 degrees"), b = e("play jazz", "Opened Spotify")
        #expect(Journal.filter([a, b], matching: "pune").map(\.id) == [a.id])
        #expect(Journal.filter([a, b], matching: "WEATHER degrees").map(\.id) == [a.id])
        #expect(Journal.filter([a, b], matching: "weather jazz").isEmpty)
        #expect(Journal.filter([e("caf\u{e9} near me")], matching: "cafe").count == 1)
        #expect(Journal.filter([a, b], matching: "   ").count == 2)
    }
    @Test func keepsTheNewestTwoHundredAndOneCopyPerRequest() {
        var list: [JournalEntry] = []
        for i in 0..<230 { list = Journal.adding(e("r\(i)", at: Double(i)), to: list) }
        #expect(list.count == 200 && list.first?.asked == "r229" && list.last?.asked == "r30")
        let again = Journal.adding(e("r229", "changed", at: 229, id: "r229"), to: list)
        #expect(again.count == 200 && again.filter { $0.id == "r229" }.count == 1 && again[0].answer == "changed")
    }
    @Test func secretsAreNeverStored() {
        #expect(Journal.entry(asked: "log in with my password hunter2", answer: "ok", started: day, seconds: 1, outcome: .worked) == nil)
        let key = Journal.entry(asked: "paste sk-proj-AbC123dEf456GhI789jKl0 into the field", answer: "Pasted sk-proj-AbC123dEf456GhI789jKl0", started: day, seconds: 1, outcome: .worked)!
        #expect(key.asked == "paste into the field" && key.answer == "Pasted")
        #expect(Journal.entry(asked: "  \n ", answer: "x", started: day, seconds: 1, outcome: .worked) == nil)
    }
    @Test func longTextIsCappedAndLinesFlattened() {
        let big = Journal.entry(asked: String(repeating: "a", count: 5000) + "\nb", answer: String(repeating: "z", count: 9000), started: day, seconds: .infinity, outcome: .failed)!
        #expect(big.asked.count == 600 && !big.asked.contains("\n") && big.answer.count == 4000 && big.seconds == 0)
    }
    @Test func groupsByDay() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let g = Journal.groups([e("a", at: 0), e("b", at: -86_400), e("c", at: -5 * 86_400)], now: day, calendar: cal)
        #expect(g.map(\.title) == ["Today", "Yesterday", "Earlier"] && g.map { $0.items.count } == [1, 1, 1])
        #expect(Journal.groups([e("a")], now: day, calendar: cal).map(\.title) == ["Today"])
    }
    @Test func durationsReadPlainly() {
        #expect(Journal.duration(0.4) == "under a second" && Journal.duration(3.2) == "3 s" && Journal.duration(60) == "1 min" && Journal.duration(125) == "2 min 5 s")
    }
    @Test func fileRoundTripsAndIsOwnerOnly() throws {
        let url = tmp(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let list = [e("one", at: 1, .stopped), e("two", at: 2, .failed)]
        Journal.save(list, to: url)
        #expect(Journal.load(url).map(\.asked) == ["two", "one"])
        #expect(Journal.load(url).map(\.outcome) == [.failed, .stopped])
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        Journal.save([], to: url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
    @Test func olderAndDamagedFilesStillLoad() {
        let old = Data(#"[{"asked":"open Chrome"},{"nope":1},{"id":"x","asked":"play jazz","answer":"ok","started":700000000,"seconds":3,"outcome":"worked"}]"#.utf8)
        let got = Journal.decode(old)
        #expect(got.count == 2 && got.contains { $0.asked == "open Chrome" && $0.outcome == .failed && $0.answer == "" })
        #expect(Journal.decode(Data("garbage".utf8)).isEmpty && Journal.decode(nil).isEmpty)
        #expect(Journal.decode(Data(#"{"version":1,"entries":[{"asked":"a"}]}"#.utf8)).count == 1)
    }
    @Test func removingOne() {
        let a = e("a"), b = e("b")
        #expect(Journal.removing("a", from: [a, b]) == [b])
    }
}
