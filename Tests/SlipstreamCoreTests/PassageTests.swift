import Foundation
import Testing
@testable import SlipstreamCore

@Suite struct PassageTests {
    private func hit(_ w: String, _ t: String, _ n: Int = 1) -> String? { Passage.find(w, which: n, in: t).map { (t as NSString).substring(with: $0) } }
    @Test func findsJustTheWordsMeant() {
        let t = "Hi \u{1F44B} team,\n\nCaf\u{E9} opens at 9. Please let me know what you think about it.\nLet me know."
        #expect(hit("let me know what you think", t) == "let me know what you think")
        #expect(hit("Let me know, what you think.", t) == "let me know what you think")
        #expect(hit("cafe opens", t) == "Caf\u{E9} opens")
        #expect(hit("let me know", t, 2) == "Let me know" && hit("let me know.", t, 0) == "Let me know.")
        #expect(hit("team cafe", t) == "team,\n\nCaf\u{E9}")
        #expect(hit("goodbye", t) == nil && hit("let me know", t, 3) == "Let me know" && hit("...", t) == nil && hit("x", "") == nil)
    }
    @Test func takesTheFieldThatMatchesBest() {
        #expect(Passage.order("First look", ["ready for a first look", "", "First look"]) == [2, 0])
        #expect(Passage.order("first look", ["ready for a first look", "First look"]) == [0, 1])
        #expect(Passage.order("First look", ["ready for a first look", "First look"], cursorInFirst: true) == [0, 1])
        #expect(Passage.order("goodbye", ["hello"]).isEmpty)
    }
    @Test func neverMoreThanWasSaid() {
        let t = "let me know what you think about it"
        #expect(Passage.asSaid(t, request: "just bold uh let me know what you think") == "let me know what you think")
        #expect(Passage.asSaid("And don\u{2019}t be late, please", request: "underline don't be late") == "don\u{2019}t be late")
        // Meant as a whole: named by a few of its words, by its ends, or not at all.
        for r in ["bold the sentence that says let me know", "bold from let me know to the end", "bold from let me know what you think to about it", "remove the signature", t] { #expect(Passage.asSaid(t, request: r) == t, "\(r)") }
        #expect(Passage.asSaid("Ana Silva", request: "bold ana") == "Ana Silva")
    }
    @Test func wholeWordsFirst() {
        #expect(Passage.find("art", in: "party art")?.location == 6)
        #expect(Passage.find("art", in: "party")?.location == 1)
        #expect(hit("dont stop", "We don\u{2019}t stop") == "don\u{2019}t stop")
    }
    @Test func readsTheLine() throws {
        #expect(try PlanLine.parse("select bring a cup") == .action(.select("bring a cup", which: 1)))
        #expect(try PlanLine.parse("select_last a cup") == .action(.select("a cup", which: 0)))
        #expect(try PlanLine.parse("select a cup | ") == .action(.select("a cup", which: 1)))
        #expect(try PlanLine.parse("select a | b") == .action(.select("a | b", which: 1)))
        #expect(throws: ActionError.self) { try PlanLine.parse("select") }
        #expect(PlanLine.plain(["select a cup", "key cmd+b", "done Bold"]))
    }
}
