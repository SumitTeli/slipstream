import Testing
@testable import SlipstreamCore

@Suite struct PlanTests {
    @Test func readsAndChecksLines() throws {
        #expect(try PlanLine.parse("press 4") == .action(.pressElement(4)))
        #expect(try PlanLine.parse("type hello there") == .action(.type("hello there")))
        #expect(try PlanLine.parse("done Opened Gmail") == .done("Opened Gmail"))
        #expect(try PlanLine.parse(" look ") == .look)
        #expect(try PlanLine.parse("") == nil)
        #expect(try PlanLine.parse("close_windows all") == .action(.closeWindows(app: nil)))
        #expect(PlanLine.mayRemember("my channel is ana cooks", afterQuestion: false) && PlanLine.mayRemember("ana cooks", afterQuestion: true))
        #expect(!PlanLine.grounded("My YouTube channel is https://www.youtube.com/@cookingwithana", in: "close all tab and open my channel"))
        #expect(PlanLine.grounded("My YouTube channel is https://www.youtube.com/@samcodes", in: "my channel is sam codes"))
        #expect(PlanLine.grounded("Always use Brave", in: "always use brave"))
        #expect(PlanLine.grounded("My blog is www.sam.com/notes", in: "this is my blog www.sam.com/notes"))
        #expect(!PlanLine.grounded("My blog is www.sam.com/private", in: "this is my blog www.sam.com/notes"))
        #expect(!PlanLine.grounded("The user is called Robert Smith", in: "open my mail"))
        #expect(!PlanLine.mayRemember("open the first result", afterQuestion: false))
        for bad in ["open_url file:///etc/passwd", "press x", "key cmd+nope", "scroll sideways"] {
            #expect(throws: ActionError.self, "\(bad)") { try PlanLine.parse(bad) }
        }
        for stray in ["rm -rf /", "Sure! I will", "Type this in", "Press 4 is the video"] { #expect(try PlanLine.parse(stray) == nil, "\(stray)") }
        #expect(PlanLine.same("Open Gmail.", "open gmail") && !PlanLine.same("open gmail", "open gmail now"))
    }
    @Test func oldNumbersNeverReachANewWindow() {
        #expect(PlanLine.moves(.raise(pid: 1, app: "Chrome", title: "YouTube")) && PlanLine.moves(.openApp("Chrome")) && !PlanLine.moves(.pressElement(2)))
        #expect(PlanLine.show(2, "Search").needsFreshLook && PlanLine.action(.pressElement(2)).needsFreshLook && !PlanLine.done("ok").needsFreshLook)
    }
    @Test func keepsTheTabOnTheSameSiteOnly() {
        let a = Action.openURL("https://www.youtube.com/results?search_query=x", app: nil), b = "com.apple.Safari"
        #expect(Quick.place(a, frontApp: b, page: "www.youtube.com") == .visit("https://www.youtube.com/results?search_query=x"))
        #expect(Quick.place(a, frontApp: b, page: "mail.google.com") == a)
        #expect(Quick.place(a, frontApp: b, page: nil) == a)
        #expect(Quick.place(a, frontApp: "com.apple.finder", page: nil) == a)
    }
}
