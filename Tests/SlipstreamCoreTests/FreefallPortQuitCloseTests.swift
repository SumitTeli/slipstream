import Testing
@testable import SlipstreamCore

/// Mac cases from Freefall's tests/test_gate_quit_close.py (MIT): quitting and closing ask,
/// other shortcuts don't. Asked to close or quit, they go ahead (the request is the yes).
@Suite struct FreefallPortQuitCloseTests {
    static func press(_ k: String, _ request: String = "") -> Verdict { Gate.check(.key(k, times: 1), GateContext(bundleID: "com.apple.safari"), request: request) }

    @Test(arguments: ["cmd+q", "cmd+w", "command+q", "cmd+option+w", "cmd+shift+w", "cmd+alt+w"])
    func quitAndCloseAsk(_ k: String) {
        #expect(Self.press(k) != .allow, "\(k)")
        #expect(Self.press(k, "open my email") != .allow, "\(k)")
    }

    @Test func logOutIsNeverSent() {
        guard case .deny = Self.press("cmd+shift+q") else { Issue.record("cmd+shift+q"); return }
    }

    @Test(arguments: ["cmd+q", "cmd+w"])
    func askedToCloseGoesAhead(_ k: String) {
        #expect(Self.press(k, "close this window") == .allow)
        #expect(Self.press(k, "quit Safari") == .allow)
        #expect(Self.press(k, "don't close it, just read it") != .allow)
    }

    @Test(arguments: ["cmd+t", "cmd+r", "cmd+l", "cmd+c", "cmd+f"])
    func otherShortcutsDoNotAsk(_ k: String) {
        #expect(Self.press(k) == .allow, "\(k)")
    }
}
