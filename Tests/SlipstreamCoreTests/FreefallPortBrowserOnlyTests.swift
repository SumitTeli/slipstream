import Testing
@testable import SlipstreamCore

/// Cases from Freefall's tests/test_instant_browser_only.py (MIT). Browser shortcuts run at once
/// only in a browser; elsewhere the same keys do something else (cmd+r runs in Xcode, replies in Mail).
@Suite(.serialized) struct FreefallPortBrowserOnlyTests {
    static let phrases = ["Open the find bar.", "find", "go back", "go forward", "reload", "refresh", "new tab", "atrás"]
    init() { Quick.browserIDs = ["com.apple.safari", "com.google.chrome"] }

    @Test(arguments: ["com.apple.dt.xcode", "com.apple.mail", "com.microsoft.vscode", "com.apple.finder", "", nil] as [String?])
    func goToTheModelOutsideABrowser(_ app: String?) {
        for t in Self.phrases { #expect(Quick.parse(t, frontApp: app) == nil, "\(t) in \(app ?? "nil")") }
    }
    @Test(arguments: ["com.apple.safari", "com.google.chrome", "COM.APPLE.SAFARI"])
    func runAtOnceInABrowser(_ app: String) {
        #expect(Quick.parse("reload", frontApp: app) == .actions([.key("cmd+r", times: 1)]))
        #expect(Quick.parse("go back", frontApp: app) == .actions([.key("cmd+[", times: 1)]))
    }
    @Test(arguments: ["com.apple.dt.xcode", "com.apple.mail", nil] as [String?])
    func undoStaysGlobal(_ app: String?) {
        #expect(Quick.parse("undo", frontApp: app) == .actions([.key("cmd+z", times: 1)]))
        #expect(Quick.parse("deshacer", frontApp: app) == .actions([.key("cmd+z", times: 1)]))
    }
    // test_open_the_find_bar_is_not_opened_as_an_app
    @Test(arguments: ["com.apple.dt.xcode", nil] as [String?])
    func findBarIsNotAnApp(_ app: String?) {
        #expect(Quick.parse("open the find bar", frontApp: app) == nil)
    }
}
