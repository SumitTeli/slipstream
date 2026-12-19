import Testing
@testable import SlipstreamCore

/// Freefall's InstantClientTests.mustDenySchemesNeverReachTheWorkspace (MIT): links that run,
/// connect or open settings never reach macOS. Here only http and https open at all.
@Suite struct FreefallPortOpenLinkTests {
    static let at = "@"
    @Test(arguments: [
        "file:///Applications/Calculator.app", "FILE:///etc/passwd", "javascript:alert(1)",
        "JavaScript:alert(document.cookie)", "data:text/html,hello", "vbscript:msgbox(1)",
        "ssh://user" + at + "example.org", "smb://server/share", "afp://server/share", "vnc://example.org",
        "tel:+15555550100", "facetime:someone" + at + "example.org",
        "x-apple.systempreferences:com.apple.preference.security", "itms-apps://apps.apple.com/app/id1",
        "vscode://file/tmp/run.sh", "shortcuts://run-shortcut?name=Anything", "terminal:ls",
        "https://example.org/%E2%80%AEfdp.exe", "https://user:secret" + at + "example.org",
        "mailto:a" + at + "example.org?cc=b" + at + "example.org", "https:///nohost", "//example.org",
    ])
    func refused(_ url: String) {
        #expect(throws: ActionError.self, "\(url)") { try ActionParser.parse(toolset: nil, name: "open_url", input: ["url": url]) }
    }
    @Test(arguments: ["https://example.com", "http://example.com/a", "HTTPS://Example.com/path?q=1#x"])
    func opened(_ url: String) {
        #expect((try? ActionParser.parse(toolset: nil, name: "open_url", input: ["url": url])) == .openURL(url, app: nil))
    }
}
