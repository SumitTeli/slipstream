import Testing
@testable import SlipstreamCore

@Suite struct EarsTests {
    @Test func keepsItsOwnPlace() {
        var e = SecondEar()
        #expect(e.take("Open Excalidraw in chrome", rest: "") == "Open Excalidraw in chrome")
        #expect(e.fresh("Open Excalidraw in chrome play Valorant live") == "play Valorant live")
        // The first one has words left over, so the two cannot be lined up yet.
        #expect(e.take("Open Excalidraw in chrome play Valorant live", rest: "and scroll down") == nil)
        #expect(e.take("Open Excalidraw in chrome play Valorant live", rest: ". ") == "play Valorant live" && e.fresh("Open Excalidraw in chrome play Valorant live") == "")
    }
    @Test func speaksUpOnlyWithSomethingNew() {
        #expect(SecondEar.useful("open excalidraw", besides: "Open Axeletro") == "open excalidraw")
        #expect(SecondEar.useful("close the tab", besides: "Close the tab.") == nil && SecondEar.useful("flowchart", besides: "flow chart") == nil && SecondEar.useful("", besides: "x") == nil && SecondEar.useful(nil, besides: "x") == nil)
        #expect(SecondEar.useful(Array(repeating: "word", count: 30).joined(separator: " "), besides: "open it") == nil)
    }
    @Test func picksNamesToListenFor() {
        #expect(SecondEar.names([["Chrome", "  Search   Console ", "ok", "12:30"], ["chrome", "Excalidraw", "a very long label that nobody would ever say"]]) == ["Chrome", "Search Console", "Excalidraw"])
        #expect(SecondEar.names([(0..<300).map { "Name\($0)x" }]).count == 100)
    }
}
