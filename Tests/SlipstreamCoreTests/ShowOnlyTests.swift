import CoreGraphics
import Foundation
import Testing
@testable import SlipstreamCore

// Follows Freefall's tests/test_guide.py and the copy cases of InstantClientTests (MIT License, Copyright (c) 2026 Freefall contributors). See THIRD_PARTY.md.
@Suite struct ShowOnlyTests {
    static let p = CGPoint(x: 5, y: 5), r = CGRect(x: 0, y: 0, width: 50, height: 50)
    /// One of every action that does something. The switch makes the compiler ask for a decision when an action is added.
    static let acting: [Action] = [
        .click(.left, count: 1, at: p, modifiers: []), .click(.right, count: 2, at: nil, modifiers: ["cmd"]), .drag(from: p, to: .zero, modifiers: []), .move(p), .mouseDown, .mouseUp,
        .scroll(.down, amount: 5, at: p, modifiers: []), .type("hello"), .paste("hello"), .select("a", which: 1), .key("Return", times: 1), .key("cmd+a", times: 1), .holdKey("shift", seconds: 1),
        .openApp("Notes"), .openURL("https://example.com", app: nil), .quitApp("Notes"), .makeFolder("~/x"), .writeFile("~/x.txt", text: "a"), .openFile("~/x.txt", app: nil), .raise(pid: 1, app: "A", title: "B"),
        .visit("https://example.com"), .closeWindow, .closeTabs, .closeWindows(app: nil), .pressElement(1), .copyPicture(r),
    ]
    @Test func everyActingCommandIsRefused() { for a in Self.acting { #expect(!ShowOnly.allows(a), "\(a)") } }
    @Test func lookingStillWorks() { for a in [Action.screenshot, .zoom(Self.r), .cursorPosition, .wait(1)] { #expect(ShowOnly.allows(a), "\(a)") } }
    @Test func onlyShowingToolsAreOffered() {
        for t in ["show", "write_on_screen", "draw_picture", "draw_on_screen", "read_page", "read_links", "zoom", "finish", "watch"] { #expect(ShowOnly.offers(tool: t), "\(t)") }
        for t in ["click", "drag", "type_text", "paste_text", "select_text", "press_keys", "scroll", "open_app", "quit_app", "open_url", "open_file", "make_folder", "write_file", "press_element", "click_color", "copy_picture", "anything_new"] { #expect(!ShowOnly.offers(tool: t), "\(t)") }
    }
    @Test func rulesThatClickAreRefused() {
        #expect(!ShowOnly.allows(Rule.chase(hex: "#ff0000")) && !ShowOnly.allows(Rule.appears("Skip", say: nil)))
        #expect(ShowOnly.allows(Rule.appears("Goal", say: "Goal!")) && ShowOnly.allows(Rule.judge("tell me when it rains")))
    }
    @Test func aPictureCopyIsCheckedAndNeverCountsAsLooking() throws {
        func parse(_ a: Any, _ b: Any, _ c: Any, _ d: Any) throws -> Action { try ActionParser.parse(toolset: nil, name: "copy_picture", input: ["x1": a, "y1": b, "x2": c, "y2": d]) }
        #expect(try parse(10, 20, 110, 70) == .copyPicture(CGRect(x: 10, y: 20, width: 100, height: 50)))
        for bad in [(10, 10, 10, 10), (100, 10, 10, 90), (10, 90, 90, 10), (0, 0, 5, 90), (0, 0, 90, 5), (-5, 0, 90, 90)] { #expect(throws: (any Error).self, "\(bad)") { try parse(bad.0, bad.1, bad.2, bad.3) } }
        #expect(throws: (any Error).self) { try parse("a", 0, 90, 90) }
        #expect(throws: (any Error).self) { try ActionParser.parse(toolset: nil, name: "copy_picture", input: ["x1": 0, "y1": 0]) }
        #expect(!Action.copyPicture(Self.r).isReadOnly)
    }
}
