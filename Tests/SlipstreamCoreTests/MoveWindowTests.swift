import Testing
@testable import SlipstreamCore

@Suite struct MoveWindowTests {
    @Test func readsWhereTo() throws {
        #expect(try ActionParser.parse(toolset: nil, name: "move_window", input: ["to": "Right screen"]) == .moveWindow("right"))
        #expect(try ActionParser.parse(toolset: nil, name: "move_window", input: ["to": "2"]) == .moveWindow("2"))
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: nil, name: "move_window", input: ["to": "moon"]) }
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: nil, name: "move_window", input: ["to": "9"]) }
    }
    @Test func fromAPlanLine() throws {
        #expect(try PlanLine.parse("move_window left") == .action(.moveWindow("left")))
    }
    @Test func neverAsksAndNotInShowOnly() {
        #expect(Gate.check(.moveWindow("next"), GateContext(), request: "move this to the other screen") == .allow)
        #expect(!ShowOnly.offers(tool: "move_window"))
    }
}

@Suite struct PlaceTests {
    @Test func movesWrittenTextAround() throws {
        #expect(try PlanLine.parse("place title centre") == .place("title", "center"))
        #expect(try PlanLine.parse("place title Top") == .place("title", "top"))
        #expect(throws: ActionError.self) { try PlanLine.parse("place title moon") }
        #expect(throws: ActionError.self) { try PlanLine.parse("place title") }
    }
}
