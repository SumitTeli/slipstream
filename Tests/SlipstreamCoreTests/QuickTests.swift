import Testing
@testable import SlipstreamCore

@Suite struct QuickTests {
    let safari = "com.apple.Safari", mail = "com.apple.mail"
    @Test func handlesFixedVocabularyWithoutAModel() {
        #expect(Quick.parse("go to github.com", frontApp: mail) == .actions([.openURL("https://github.com", app: nil)]))
        #expect(Quick.parse("go to github.com", frontApp: safari, page: "www.github.com") == .actions([.visit("https://github.com")]))
        #expect(Quick.parse("scroll down", frontApp: nil) == .actions([.scroll(.down, amount: 8, at: nil, modifiers: [])]))
        #expect(Quick.parse("Type Hello there", frontApp: mail) == .actions([.type("Hello there")]))
    }
    /// Meaning is the model's job. If one of these starts matching here, someone hardcoded a topic.
    @Test func neverGuessesMeaning() {
        for s in ["search Mr Beast on YouTube", "open YouTube and search cats", "open my channel", "search for salt and pepper", "google the weather", "play music"] {
            #expect(Quick.parse(s, frontApp: safari, page: "www.youtube.com") == nil, "\(s)")
        }
    }
    @Test func leavesHarderRequestsToTheModel() {
        for s in ["search for cats and click the first result", "open Safari and search for cats and then book one", "open Notes and write a poem",
                  "search this page for refunds", "type hello and press return", "click the blue one and then save it"] {
            #expect(Quick.parse(s, frontApp: safari, page: "www.google.com") == nil, "\(s)")
        }
        #expect(Quick.parse("search for the invoice", frontApp: mail) == nil)
    }
    @Test func opensEarlyOnlyWhenTheAppNameIsFinished() {
        #expect(Quick.early("open Safari") == nil)
        #expect(Quick.early("open Safari and") == nil)
        #expect(Quick.early("Open Safari and search") == "Safari")
        #expect(Quick.early("do not open Safari and search") == nil)
    }
    @Test func clicksOnlyOneExactMatch() {
        #expect(Quick.parse("Click on the Save button", frontApp: mail) == .click("Save"))
        #expect(Quick.match("Save", in: ["Cancel", "Save", "Save As\u{2026}"]) == 1)
        #expect(Quick.match("Edit", in: ["Edit", "Edit"]) == nil)
        #expect(Quick.match("Delete", in: ["Save"]) == nil)
    }
    @Test func closingAnAppNeedsNoModelAndNoQuestion() {
        #expect(Quick.parse("Close Brave browser.", frontApp: safari) == .actions([.quitApp("brave browser")]))
        #expect(Quick.parse("quit the Notes app", frontApp: safari) == .actions([.quitApp("notes")]))
        #expect(Quick.parse("close this tab", frontApp: safari) == .actions([.key("cmd+w", times: 1)]))
        #expect(Quick.parse("Close all windows.", frontApp: safari) == .actions([.closeWindows(app: nil)]))
        #expect(Quick.parse("close all Chrome windows", frontApp: safari) == .actions([.closeWindows(app: "chrome")]))
        #expect(Quick.parse("close all windows in Google Chrome", frontApp: safari) == .actions([.closeWindows(app: "google chrome")]))
        #expect(Quick.parse("close this window", frontApp: safari) == .actions([.closeWindow]))
        #expect(Gate.check(.closeWindows(app: nil), .init(), request: "close all windows") == .confirm("Close every window in all apps"))
        #expect(Gate.check(.closeWindows(app: "chrome"), .init(), request: "close all chrome windows") == .allow)
        for s in ["close it", "close the first one", "close all the tabs on the left"] { #expect(Quick.parse(s, frontApp: safari) == nil, "\(s)") }
        #expect(Gate.check(.quitApp("brave"), .init(), request: "close brave browser") == .allow)
        #expect(Gate.check(.quitApp("brave"), .init(), request: "find flights") == .confirm("Close brave"))
        #expect(Gate.check(.quitApp("brave"), .init(), request: "search, but don't close brave") == .confirm("Close brave"))
        #expect(Gate.check(.key("cmd+q", times: 1), .init(), request: "quit Safari") == .allow)
    }
    @Test func tabsAndMyChannel() {
        for s in ["close all tabs", "Close all tab.", "close all the tabs"] { #expect(Quick.parse(s, frontApp: safari) == .actions([.closeTabs]), "\(s)") }
        var t = Talk()
        #expect(t.finish("close all tabs and open my channel", frontApp: mail, page: nil) == ["close all tabs", "open my channel"])
    }
    @Test func urlsMustBeWebPages() {
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: nil, name: "open_url", input: ["url": "file:///etc/passwd"]) }
        #expect(throws: ActionError.self) { try ActionParser.parse(toolset: nil, name: "open_url", input: ["url": "https://"]) }
        #expect(throws: Never.self) { try ActionParser.parse(toolset: nil, name: "open_url", input: ["url": "https://example.com/a?b=c"]) }
    }
}
