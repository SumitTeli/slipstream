import CoreGraphics
import Foundation
import Testing
@testable import SlipstreamCore

@Suite struct CoreTests {
    @Test func parsesClicksAndRejectsBadInput() throws {
        let a = try ActionParser.parse(toolset: "computer", name: "left_click", input: ["coordinate": [10, 20], "text": "shift"])
        #expect(a == .click(.left, count: 1, at: CGPoint(x: 10, y: 20), modifiers: ["shift"]))
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: "computer", name: "left_click", input: ["coordinate": [10]]) }
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: "computer", name: "left_click", input: ["coordinate": [-5, 2]]) }
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: nil, name: "left_click", input: [:]) }
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: "computer", name: "rm", input: [:]) }
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: "computer", name: "key", input: ["text": "a", "repeat": 5000]) }
    }

    @Test func parsesPlainTools() throws {
        func p(_ n: String, _ i: [String: Any]) throws -> Action { try ActionParser.parse(toolset: nil, name: n, input: i) }
        #expect(try p("click", ["x": 10, "y": 20]) == .click(.left, count: 1, at: CGPoint(x: 10, y: 20), modifiers: []))
        #expect(try p("click", ["x": 1, "y": 2, "button": "right", "count": 2]) == .click(.right, count: 2, at: CGPoint(x: 1, y: 2), modifiers: []))
        #expect(try p("drag", ["x1": 1, "y1": 2, "x2": 3, "y2": 4]) == .drag(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 3, y: 4), modifiers: []))
        #expect(try p("press_keys", ["keys": "cmd+s"]) == .key("cmd+s", times: 1))
        #expect(try p("zoom", ["x1": 0, "y1": 0, "x2": 50, "y2": 40]) == .zoom(CGRect(x: 0, y: 0, width: 50, height: 40)))
        for (n, i) in [("click", ["x": 1]), ("click", ["x": -4, "y": 2]), ("click", ["x": 1, "y": 2, "count": 9]), ("scroll", ["x": 1, "y": 1, "direction": "in"]), ("zoom", ["x1": 9, "y1": 0, "x2": 5, "y2": 4])] as [(String, [String: Any])] {
            #expect(throws: ActionError.self, "\(n)") { try p(n, i) }
        }
    }
    @Test func parsesKeys() throws {
        #expect(try Keys.parse("cmd+shift+T") == KeyCombo(flags: [.maskCommand, .maskShift], named: nil, character: "t"))
        #expect(try Keys.parse("Return").named == 36)
        #expect(try Keys.parse("cmd++") == KeyCombo(flags: .maskCommand, named: nil, character: "+"))
        #expect(try Keys.parse("+").character == "+")
        #expect(throws: ActionError.self) { try Keys.parse("cmd+nonsense") }
        #expect(throws: ActionError.self) { try Keys.parse("foo+a") }
    }

    @Test func gateAsksBeforeRiskyThings() {
        let click = Action.click(.left, count: 1, at: nil, modifiers: [])
        func isConfirm(_ v: Verdict) -> Bool { if case .confirm = v { return true }; return false }
        func isDeny(_ v: Verdict) -> Bool { if case .deny = v { return true }; return false }
        #expect(isConfirm(Gate.check(click, .init(label: "Send"))))
        #expect(isConfirm(Gate.check(click, .init(label: "Don\u{2019}t Save"))))
        #expect(isConfirm(Gate.check(.pressElement(3), .init(label: "Delete account"))))
        #expect(Gate.check(click, .init(label: "Sender name")) == .allow)
        #expect(Gate.check(click, .init(label: "Search")) == .allow)
        #expect(isDeny(Gate.check(.type("hunter2"), .init(secureField: true))))
        #expect(isConfirm(Gate.check(.type("hi\n"), .init(bundleID: "com.apple.MobileSMS"))))
        #expect(isConfirm(Gate.check(.key("Return", times: 1), .init(bundleID: "com.apple.Terminal"))))
        #expect(isConfirm(Gate.check(.key("space", times: 1), .init(label: "Delete"))))
        #expect(Gate.check(.key("Return", times: 1), .init(bundleID: "com.apple.Safari")) == .allow)
        #expect(isConfirm(Gate.check(.key("cmd+q", times: 1), .init())))
    }

    @Test func instantOnlyTakesSimpleRequests() {
        #expect(Instant.parse("Scroll down.") == .scroll(.down, amount: 8, at: nil, modifiers: []))
        #expect(Instant.parse("open Safari") == .openApp("safari"))
        #expect(Instant.parse("Open Safari and search for cats") == nil)
        #expect(Instant.parse("open the file") == nil)
        #expect(Instant.parse("what is on my screen") == nil)
    }

    @Test func mapsCoordinatesBothWays() throws {
        let m = ScreenMap(image: CGSize(width: 1280, height: 800), display: CGRect(x: 100, y: 50, width: 2560, height: 1600))
        #expect(try m.toScreen(CGPoint(x: 640, y: 400)) == CGPoint(x: 1380, y: 850))
        #expect(m.toImage(CGPoint(x: 1380, y: 850)) == CGPoint(x: 640, y: 400))
        #expect(throws: ActionError.self) { try m.toScreen(CGPoint(x: 1300, y: 10)) }
        #expect(ScreenMap.imageSize(for: CGSize(width: 1512, height: 982)) == CGSize(width: 1280, height: 831))
    }

    @Test func emitsToolCallBeforeMessageEnds() {
        let a = MessageAssembler()
        func feed(_ s: String) -> [StreamEvent] { a.feed(Data(s.utf8)) }
        _ = feed(#"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#)
        _ = feed(#"{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"abc"}}"#)
        _ = feed(#"{"type":"content_block_stop","index":0}"#)
        _ = feed(#"{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t1","name":"left_click","toolset_name":"computer","input":{}}}"#)
        _ = feed(#"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"coordinate\":[1,"}}"#)
        _ = feed(#"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"2]}"}}"#)
        let events = feed(#"{"type":"content_block_stop","index":1}"#)
        guard case .tool(let c)? = events.first else { Issue.record("no tool call"); return }
        #expect(c.toolset == "computer" && c.id == "t1")
        #expect(c.input?["coordinate"] as? [Int] == [1, 2])
        #expect(!a.finished)
        #expect(a.content.first?["signature"] as? String == "abc")
        #expect(a.content.count == 2)
    }

    @Test func percentiles() {
        #expect(Stats.percentile([1, 2, 3, 4], 50) == 2)
        #expect(Stats.percentile([1, 2, 3, 4], 95) == 4)
        #expect(Stats.percentile([], 50) == nil)
    }
}
