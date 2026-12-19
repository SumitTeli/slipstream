import Foundation
import Testing
@testable import SlipstreamCore

// Shapes follow Freefall's PointerToleranceTests (MIT License, Copyright (c) 2026 Freefall contributors): the default equals the old rule, drift just below
// and just above each tolerance, and clicks and keys never depend on it. See THIRD_PARTY.md.
@Suite struct TakeoverTests {
    /// The rule the app had before there was a setting.
    struct Old { var strayed = 0.0, movedAt = 0.0
        mutating func moves(_ dx: Double, _ dy: Double, _ t: Double) -> Bool { strayed = t - movedAt > 0.4 ? 0 : strayed + hypot(dx, dy); movedAt = t; return strayed > 160 } }

    @Test func normalIsExactlyTheOldRule() {
        var old = Old(), new = Takeover(.normal)
        var t = 1.0
        for i in 0..<400 { // a mix of pauses and bursts
            t += i % 37 == 0 ? 0.6 : 0.02
            let dx = Double(i % 7) * 1.5, dy = Double(i % 5) - 2
            let a = old.moves(dx, dy, t), b = new.moves(dx: dx, dy: dy, at: t)
            #expect(a == b)
        }
        #expect(Tolerance.standard == .normal && Tolerance(stored: nil) == .normal && Tolerance(stored: "bogus") == .normal && Tolerance(stored: "relaxed") == .relaxed)
    }
    func drift(_ t: Tolerance, total: Double, events: Int = 20, span: Double = 0.4) -> Bool {
        var k = Takeover(t); var hit = k.moves(dx: 0, dy: 0, at: 9.99)  // starts the count
        for i in 0..<events { hit = k.moves(dx: total / Double(events), dy: 0, at: 10 + span * Double(i) / Double(events)) || hit }
        return hit
    }
    @Test func justBelowAndJustAboveEachTolerance() {
        #expect(!drift(.normal, total: 159) && drift(.normal, total: 161))
        #expect(!drift(.relaxed, total: 399) && drift(.relaxed, total: 401))
        #expect(!drift(.relaxed, total: 300) && drift(.normal, total: 300))  // a gamepad drifting 300 points
    }
    @Test func aPauseStartsTheCountAgain() {
        var k = Takeover(.normal)
        let a = k.moves(dx: 150, dy: 0, at: 1), b = k.moves(dx: 150, dy: 0, at: 1.2), c = k.moves(dx: 20, dy: 0, at: 1.25)  // the first move after a pause only starts the count
        let p = k.moves(dx: 150, dy: 0, at: 2), q = k.moves(dx: 150, dy: 0, at: 2.5)  // a pause: counted afresh
        #expect(!p && !q)
        k.reset()
        let d = k.moves(dx: 20, dy: 0, at: 2.6)
        #expect(!a && !b && c && !d)
    }
    @Test func scrollingTakesOverButABrushOfTheTrackpadDoesNot() {
        var k = Takeover(.normal)
        let a = k.scrolls(dx: 0, dy: 8, lines: false, at: 1), b = k.scrolls(dx: 0, dy: 10, lines: false, at: 1.05)  // small events
        let c = k.scrolls(dx: 0, dy: 20, lines: false, at: 1.1)  // 38 points in a row
        #expect(!a && !b && c)
        var wheel = Takeover(.normal)
        let w1 = wheel.scrolls(dx: 0, dy: 1, lines: true, at: 2), w2 = wheel.scrolls(dx: 0, dy: 1, lines: true, at: 2.1)  // two notches
        let w3 = wheel.scrolls(dx: 0, dy: 2, lines: true, at: 2.2)  // four
        #expect(!w1 && !w2 && w3)
        var slow = Takeover(.normal), ever = false  // one notch every second never adds up
        for i in 0..<20 { ever = slow.scrolls(dx: 0, dy: 1, lines: true, at: Double(i)) || ever }
        #expect(!ever)
    }
    @Test func relaxedNeedsMoreScrollingToo() {
        var n = Takeover(.normal), r = Takeover(.relaxed)
        var gotN = false, gotR = false
        for i in 0..<5 { gotN = n.scrolls(dx: 0, dy: 20, lines: false, at: 1 + Double(i) * 0.05) || gotN; gotR = r.scrolls(dx: 0, dy: 20, lines: false, at: 1 + Double(i) * 0.05) || gotR }
        let more = r.scrolls(dx: 0, dy: 40, lines: false, at: 1.3)
        #expect(gotN && !gotR && more)  // 100 points, then 140
        #expect(Tolerance.relaxed.moveTravel > Tolerance.normal.moveTravel && Tolerance.allCases.count == 2)
    }
    @Test func menuIconShowsIdleListeningWorking() {
        #expect(Activity(listening: false, working: false) == .idle && Activity(listening: true, working: false) == .listening && Activity(listening: true, working: true) == .working)
        #expect(Set([Activity.idle, .listening, .working].map(\.symbol)).count == 3 && Activity.idle.symbol == "cursorarrow.motionlines")
        #expect(Activity.listening.label.contains("listening") && Activity.working.label.contains("working") && Activity.idle.label == "Slipstream")
    }
}

@Suite struct HousekeepingTests {
    func dir() -> URL { let d = FileManager.default.temporaryDirectory.appendingPathComponent("slipstream-test-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }

    @Test func aSecondCopyQuitsAndTheFirstComesToTheFront() {
        #expect(SingleInstance.decide(me: 10, running: [10], restartedFrom: nil) == .go)
        #expect(SingleInstance.decide(me: 10, running: [], restartedFrom: nil) == .go)
        #expect(SingleInstance.decide(me: 10, running: [7, 10], restartedFrom: nil) == .stand(activate: 7))
        #expect(SingleInstance.decide(me: 10, running: [10, 7, 7], restartedFrom: nil) == .stand(activate: 7))
    }
    @Test func aRestartWaitsForTheOldCopyInsteadOfQuitting() {
        #expect(SingleInstance.decide(me: 10, running: [7, 10], restartedFrom: 7) == .waitThenGo(7))
        #expect(SingleInstance.decide(me: 10, running: [10], restartedFrom: 7) == .go)  // the old one is already gone
        // A third copy that is not the one being replaced still wins.
        #expect(SingleInstance.decide(me: 10, running: [7, 8, 10], restartedFrom: 7) == .stand(activate: 8))
        #expect(SingleInstance.restartedFrom(["x", "--restarted-from", "42"]) == 42)
        #expect(SingleInstance.restartedFrom(["--restarted-from"]) == nil && SingleInstance.restartedFrom(["--restarted-from", "abc"]) == nil && SingleInstance.restartedFrom([]) == nil)
    }
    @Test func logsRollOverAtTheLimitKeepingOneOldFile() throws {
        let d = dir(); defer { try? FileManager.default.removeItem(at: d) }
        let log = d.appendingPathComponent("events.log")
        try Data(repeating: 65, count: 99).write(to: log)
        #expect(!LogRotation.rotateIfNeeded(log, limit: 100) && FileManager.default.fileExists(atPath: log.path))
        try Data(repeating: 66, count: 100).write(to: log)
        #expect(LogRotation.rotateIfNeeded(log, limit: 100))
        let first = try Data(contentsOf: LogRotation.old(log)).first
        #expect(!FileManager.default.fileExists(atPath: log.path) && first == 66)
        // The next time the old file is replaced, never kept twice.
        try Data(repeating: 67, count: 150).write(to: log)
        let rolled = LogRotation.rotateIfNeeded(log, limit: 100), second = try Data(contentsOf: LogRotation.old(log)).first
        #expect(rolled && second == 67)
        let files = try FileManager.default.contentsOfDirectory(atPath: d.path).count
        #expect(files == 1)
        #expect(!LogRotation.rotateIfNeeded(d.appendingPathComponent("missing.log"), limit: 1))
        #expect(LogRotation.limit == 5 * 1024 * 1024)
    }
}
