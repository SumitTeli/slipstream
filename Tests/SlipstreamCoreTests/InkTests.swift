import CoreGraphics
import Testing
@testable import SlipstreamCore

@Suite struct InkTests {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 700)
    @Test func labelsStayOnScreenAndApart() {
        let boxes = [CGRect(x: 940, y: 5, width: 50, height: 20), CGRect(x: 10, y: 10, width: 60, height: 24), CGRect(x: 80, y: 10, width: 60, height: 24), CGRect(x: 10, y: 660, width: 60, height: 30)]
        let labels = Ink.place(boxes, sizes: Array(repeating: CGSize(width: 220, height: 34), count: 4), in: screen)
        for (i, l) in labels.enumerated() {
            #expect(screen.contains(l), "label \(i)")
            for b in boxes { #expect(!b.intersects(l), "label \(i) covers a box") }
            for (j, o) in labels.enumerated() where j != i { #expect(!o.intersects(l), "labels \(i) and \(j) overlap") }
        }
    }
    @Test func picturesSitSideBySide() {
        let s = CGSize(width: 200, height: 200)
        var taken: [CGRect] = []
        for i in 0..<4 {
            let r = Ink.placeBeside(s, avoiding: taken, in: screen)
            #expect(screen.contains(r) && !taken.contains { $0.intersects(r) }, "picture \(i)")
            taken.append(r)
        }
        #expect(taken[0].midX == 500)
    }
    @Test func cardAvoidsTheDrawings() {
        let size = CGSize(width: 440, height: 70), taken = [CGRect(x: 400, y: 520, width: 320, height: 60)]
        let c = Ink.placeCard(size, avoiding: taken, in: screen)
        #expect(screen.contains(c) && !c.intersects(taken[0]))
    }
    @Test func shapesAreCheckedAndMoveToTheRightScreen() throws {
        let m = ScreenMap(image: CGSize(width: 1000, height: 500), display: CGRect(x: -2000, y: 0, width: 2000, height: 1000))
        let c = try Sketch(name: "a", kind: "circle", numbers: [100, 50, 10]).onScreen(m)
        #expect(c.points == [CGPoint(x: -1800, y: 100)] && c.radius == 20)
        #expect(try Sketch(name: "p", kind: "path", numbers: [0, 0, 5, 5, 9, 2]).points.count == 3)
        for (k, n) in [("star", [1.0, 2]), ("line", [1, 2, 3]), ("circle", [1, 2, -4]), ("path", [1, 2, 3]), ("box", [1, 1, 0, 5]), ("line", [1, 2, .infinity, 4])] {
            #expect(throws: ActionError.self, "\(k)") { try Sketch(name: "x", kind: k, numbers: n) }
        }
    }
    @Test func picturesMayOnlyDraw() throws {
        let ok = #"<svg viewBox="0 0 10 10"><circle cx="5" cy="5" r="4" fill="gold"/></svg>"#
        #expect(try Picture.clean("Here: " + ok + " done").hasPrefix("<svg xmlns="))
        #expect(try PlanLine.parse("picture face " + ok) == .picture("face", svg: try Picture.clean(ok)))
        for bad in [#"<svg viewBox="0 0 1 1"><script>1</script></svg>"#, #"<svg viewBox="0 0 1 1"><image href="http://x.test/a.png"/></svg>"#, #"<svg viewBox="0 0 1 1" onload="x()"></svg>"#,
                    #"<svg viewBox="0 0 1 1"><rect fill="url(http://x.test)"/></svg>"#, #"<svg viewBox="0 0 1 1"><circle"#, "<svg><circle/></svg>", #"<svg viewBox="0 0 200 200"></svg>"#, "a smiley"] {
            #expect(throws: ActionError.self, "\(bad)") { try Picture.clean(bad) }
        }
        #expect(throws: Never.self) { try Picture.clean(#"<svg viewBox="0 0 1 1"><defs><linearGradient id="g"/></defs><rect fill="url(#g)" font-style="normal"/></svg>"#) }
    }
    @Test func readsDrawingLines() throws {
        #expect(try PlanLine.parse("show 4 Open the File menu") == .show(4, "Open the File menu"))
        #expect(try PlanLine.parse("explain Layers stack like paper.") == .explain("Layers stack like paper."))
        #expect(try PlanLine.parse("color #22cc88") == .color("#22cc88"))
        #expect(try PlanLine.parse("clear") == .clear)
        #expect(throws: ActionError.self) { try PlanLine.parse("show the button") }
        #expect(throws: ActionError.self) { try PlanLine.parse("color greenish") }
        #expect(Ink.darkText(on: Ink.rgb("#ffffff")!) && !Ink.darkText(on: Ink.rgb("#102040")!))
    }
}
