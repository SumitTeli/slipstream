import CoreGraphics
import Testing
@testable import SlipstreamCore

@Suite struct WatchTests {
    @Test func firesOncePerAppearance() {
        var e = Edge()
        #expect([false, true, true, false, true].map { e.rises($0) } == [false, true, false, false, true])
    }
    @Test func oneEventCountsOnce() {
        var m = Moment()
        func check(_ view: String) -> Bool { m.worthChecking(view) }
        // Too early at first, then the same view again, then the real thing.
        let first = [check("both hands up"), check("both hands up"), check("one of them has won")]
        #expect(first == [true, false, true])
        m.dealtWith("a win, then write score 1")
        let held = check("still showing the win")
        #expect(!held)
        m.over()
        let again = check("one of them has won")
        #expect(again && m.earlier.count == 1)
    }
    @Test func findsAColouredTarget() {
        let w = 1280, h = 800
        var px = [UInt8](repeating: 30, count: w * h * 4)
        func paint(_ x0: Int, _ y0: Int, _ s: Int) { for y in y0..<y0 + s { for x in x0..<x0 + s { let i = (y * w + x) * 4; px[i] = 250; px[i + 1] = 150; px[i + 2] = 60 } } }
        func find() -> CGPoint? { px.withUnsafeBufferPointer { Target.find($0.baseAddress!, width: w, height: h, rowBytes: w * 4, r: 60, g: 150, b: 250) } }
        #expect(find() == nil)
        paint(700, 333, 40)
        let p = find()
        #expect(p.map { abs($0.x - 720) < 4 && abs($0.y - 353) < 4 } == true)
        // A stray speck of the same colour must not pull it away.
        paint(10, 10, 9)
        #expect(find().map { abs($0.x - 720) < 4 } == true)
    }
    @Test func readsWatchAndNoteLines() throws {
        #expect(try PlanLine.parse("whenever Skip Ad | press") == .rule(.appears("Skip Ad", say: nil)))
        #expect(try PlanLine.parse("whenever Download complete | say Your download is ready") == .rule(.appears("Download complete", say: "Your download is ready")))
        #expect(try PlanLine.parse("watch when the left player wins, add a point") == .rule(.judge("when the left player wins, add a point")))
        #expect(try PlanLine.parse("write score Left 1, Right 0") == .write("score", "Left 1, Right 0"))
        #expect(try PlanLine.parse("write list Milk / Eggs") == .write("list", "Milk\nEggs"))
        #expect(try PlanLine.parse("erase score") == .erase("score"))
        #expect(try PlanLine.parse("chase") == .chase)
        #expect(try PlanLine.parse("size huge") == .size("huge"))
        #expect(throws: ActionError.self) { try PlanLine.parse("whenever Skip Ad") }
        #expect(throws: ActionError.self) { try PlanLine.parse("size enormous") }
    }
    @Test func saidDirectionsBecomeKeys() {
        #expect(Instant.keys("left, down, left up") == ["Left", "Down", "Left", "Up"])
        #expect(Instant.keys("Left.") == ["Left"])
        #expect(Instant.keys("the left one") == nil && Instant.keys("go left") == nil)
    }
    @Test func somethingThatGoesOnIsCheckedAgain() {
        var m = Moment()
        var first = m.worthChecking("a drawing")
        #expect(first)
        m.goesOn("a drawing, then type cat")
        #expect(!m.isDone)
        first = m.worthChecking("a drawing")
        #expect(first)
        #expect(m.earlier == ["a drawing, then type cat"])
        m.dealtWith("a drawing, then type dog")
        let after = m.worthChecking("a bigger drawing")
        #expect(!after)
    }
    @Test func aSettledMomentIsLookedAtAgainLater() {
        var m = Moment()
        var ok = m.worthChecking("a drawing", at: 100)
        #expect(ok)
        m.dealtWith("a drawing, then type cat", at: 100)
        ok = m.worthChecking("a bigger drawing", at: 103)
        #expect(!ok)
        ok = m.worthChecking("a bigger drawing", at: 100 + Moment.recheck)
        #expect(ok)
        // Three looks that changed nothing do not end it for good.
        for v in ["a", "b", "c"] { _ = m.worthChecking(v, at: 107) }
        ok = m.worthChecking("d", at: 108)
        #expect(!ok)
        ok = m.worthChecking("d", at: 120)
        #expect(ok)
        m.goesOn(nil)
        #expect(m.earlier == ["a drawing, then type cat"])
    }
}
