import Testing
@testable import SlipstreamCore

/// Freefall's tests/test_element_text.py (MIT): names hidden by invisible characters are still read.
@Suite struct FreefallPortElementTextTests {
    @Test(arguments: ["Se\u{200B}\u{200D}nd\u{00AD}", "\u{2066}Delete\u{2069}", "S\u{FE0F}end", "Pa\u{200C}y now", "Sub\u{2060}mit"])
    func hiddenRiskyNamesAsk(_ label: String) {
        #expect(Risk.risky(label), "\(label.unicodeScalars.map { String($0.value, radix: 16) })")
    }
}

/// test_clean_text_normalizes_before_capping
@Suite struct FreefallPortShownTextTests {
    @Test(arguments: [
        ("", ""), ("    ", ""),
        ("  Café   検索  ✅  ", "Café 検索 ✅"),
        ("Se\u{200B}\u{200D}nd\u{00AD}", "Send"),
        ("\u{2066}A\u{2069}\tB\r\nC\u{0}D\u{00A0}E\u{2028}F", "A B C D E F"),
        ("\u{200B}" + String(repeating: "\u{200B}", count: 199) + String(repeating: "y", count: 201), String(repeating: "y", count: 200)),
    ])
    func cleans(_ raw: String, _ want: String) {
        #expect(ShownText.clean(raw) == want, "\(raw.debugDescription)")
    }
    @Test func longLeadingSpaceDoesNotEatTheCap() {
        let s = String(repeating: "  ", count: 200) + String(repeating: "x", count: 199) + "   next"
        #expect(ShownText.clean(s) == String(repeating: "x", count: 199) + " ")
    }
}

/// Freefall's ElementContextTests (MIT): unnamed icons take the nearest named group's name, never a window's title.
@Suite struct FreefallPortControlNameTests {
    static let actionable: Set<String> = ["AXButton", "AXLink"], text: Set<String> = ["AXTextField"]
    static func pick(_ chain: [(String, String?)]) -> String? {
        var it = chain.makeIterator()
        return ControlName.pick({ it.next().map { (role: $0.0, name: $0.1) } }, actionable: actionable, isText: text)
    }
    @Test func ownNameWins() { #expect(Self.pick([("AXButton", "Send"), ("AXGroup", "Toolbar")]) == "Send") }
    @Test func iconInheritsItsGroup() {
        #expect(Self.pick([("AXButton", nil), ("AXGroup", "Delete account"), ("AXWindow", "Settings")]) == "Delete account")
        #expect(Self.pick([("AXImage", nil), ("AXButton", nil), ("AXGroup", nil), ("AXGroup", "Message actions")]) == "Message actions")
    }
    @Test func neverAWindowOrPageTitle() {
        #expect(Self.pick([("AXButton", nil), ("AXWindow", "Blog post draft")]) == nil)
        #expect(Self.pick([("AXButton", nil), ("AXGroup", nil), ("AXWebArea", "Delete your account - Example")]) == nil)
    }
    @Test func namedPictureInsideAButton() { #expect(Self.pick([("AXImage", "Trash"), ("AXButton", nil)]) == "Trash") }
    @Test func textFieldByTitleOnly() {
        #expect(Self.pick([("AXTextField", nil), ("AXGroup", "Send")]) == "text field")
        #expect(Self.pick([("AXTextField", "To")]) == "To")
    }
    @Test func plainTextUnderAPoint() { #expect(Self.pick([("AXStaticText", "Hello"), ("AXGroup", nil)]) == "Hello") }
}
