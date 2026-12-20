import Testing
import CoreGraphics
@testable import SlipstreamCore

/// Ideas taken from DeskDive (MIT OR Apache-2.0): instant "select all", and the window check behind its frame gate.
@Suite struct DeskDivePortTests {
    @Test func selectAllRunsWithoutTheModel() {
        #expect(Instant.parse("select all") == .key("cmd+a", times: 1))
        #expect(Instant.parse("Select all, please.") == .key("cmd+a", times: 1))
        #expect(Instant.parse("select all the text in the email") == nil)
        #expect(Instant.parse("\"select all\"") == nil)
    }
    @Test func sameWindowsCompareEqual() {
        let a = WindowStack([.init(id: 1, owner: 10, frame: CGRect(x: 0, y: 0, width: 100, height: 100))])
        var b = a
        #expect(a == b)
        b.items[0].frame.origin.x = 5
        #expect(a != b)
    }
}
