import Testing
import Foundation
@testable import SlipstreamCore

/// Freefall's instant-command cases (tests/test_instant.py), checked against Slipstream's own instant grammar.
/// Amounts differ by design (Slipstream counts wheel notches); what must match is whether a phrase runs without the model, and as what.
@Suite struct FreefallPortInstantTests {
    enum Kind { case scroll, key, click, type, open }
    static func kind(_ a: Action?) -> Kind? {
        switch a {
        case .scroll?: return .scroll
        case .key?: return .key
        case .click?: return .click
        case .type?: return .type
        case .openApp?, .openFile?: return .open
        default: return nil
        }
    }
    // Freefall: test_instant.py::test_grammar_matches
    @Test(arguments: [
        ("scroll down", Kind.scroll), ("Scroll up 5", .scroll), ("scroll down by 2 notches", .scroll), ("scroll down a bit", .scroll),
        ("scroll up a lot", .scroll), ("please scroll down.", .scroll), ("Scroll down a full page", .scroll), ("scroll down a page", .scroll),
        ("scroll up one whole screen", .scroll), ("scroll down 2 pages", .scroll), ("scroll down three pages", .scroll), ("scroll up half a page", .scroll),
        ("page down", .scroll), ("Page up.", .scroll), ("next tab", .key), ("go to the previous tab", .key), ("zoom in", .key), ("zoom out", .key),
        ("press cmd+t", .key), ("press\tcmd+t", .key), ("press\u{00a0}cmd+t", .key), ("press command shift t", .key), ("press return", .key),
        ("double click", .click), ("double\tclick", .click), ("right-click here", .click), ("right\u{00a0}click", .click), ("double  click", .click),
        ("right  click", .click), ("right\u{2003}click", .click),
        ("open Safari", .open), ("open\tSafari", .open), ("open\u{00a0}Safari", .open), ("open System Settings", .open),
    ])
    func matches(_ text: String, _ want: Kind) {
        #expect(Self.kind(Instant.parse(text)) == want, "\(text)")
    }
    // By choice: "type X" waits for the model, which knows where the cursor is (Freefall types at once).
    // Freefall: test_instant.py::test_everything_else_goes_to_the_model
    @Test(arguments: ["find the cheapest flight to Lisbon", "open settings and turn on dark mode", "open the file in Preview", "type a reply to Anna",
                      "press the blue button", "scroll down and click buy", "scroll down 500", "click the Send button", "", "   ", "type", "open",
                      "another tab", "go to the next page of results", "scroll down a page and click the link", "scroll down 40 pages"])
    func goesToTheModel(_ text: String) {
        Instant.lastScroll = nil
        #expect(Instant.parse(text) == nil, "\(text)")
    }
    // Freefall: test_instant.py::test_again_and_a_little_more_only_within_15_s_of_a_scroll
    @Test func againOnlyRightAfterAScroll() {
        Instant.lastScroll = nil
        #expect(Instant.parse("again") == nil)
        #expect(Instant.parse("a little more") == nil)
    }
    // Freefall: test_instant.py::test_padded_requests_match_or_fall_through_promptly
    @Test func longPaddingIsQuick() {
        let gap = String(repeating: " ", count: 1900)
        let t = Date()
        _ = Instant.parse("type \"A\(gap)B\"")
        _ = Instant.parse("press ctrl\(gap)t")
        #expect(Instant.parse("open Notes\(gap)and type hello") == nil)
        #expect(Instant.parse("scroll down,\(gap)please continue") == nil)
        #expect(Date().timeIntervalSince(t) < 0.2)
    }
}
