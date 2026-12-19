import Testing
@testable import SlipstreamCore

/// Freefall: tests/test_mouse_hold.py::test_mouse_hold_is_risk_checked (MIT).
/// Holding the button down over something is judged like a click on it.
@Suite struct FreefallPortMouseHoldTests {
    @Test(arguments: [Action.mouseDown, .mouseUp])
    func holdOnARiskyButtonAsks(_ a: Action) {
        #expect(Gate.check(a, GateContext(label: "Delete account")) != .allow)
        #expect(Gate.check(a, GateContext(label: "Canvas")) == .allow)
    }
}
