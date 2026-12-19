import Testing
import Foundation
@testable import SlipstreamCore

@Suite struct LaunchAuditTests {
    @Test func readerStaysOffThisMacAndTheHomeNetwork() {
        for bad in ["http://0x7f.0.0.1/", "http://127.0.0.1/", "http://foo.localhost/", "http://nas.lan/", "http://x.internal./", "http://printer.local./", "http://[::1]/"] {
            #expect(Page.mayFetch(bad) == nil, "\(bad)")
        }
        for good in ["https://cafe.de/menu", "https://bad.de", "https://en.wikipedia.org/wiki/India", "https://abc.com"] {
            #expect(Page.mayFetch(good) != nil, "\(good)")
        }
    }
    @Test func disguisedLinksAreNotOpened() {
        for bad in ["https://paypal.com@evil.com/", "https://evil.com\\@paypal.com", "https://a.com/%0Aset", "https://a.com/\u{202E}moc.lapyap"] {
            #expect(throws: ActionError.self, "\(bad)") { try ActionParser.parse(toolset: nil, name: "open_url", input: ["url": bad]) }
        }
        #expect((try? ActionParser.parse(toolset: nil, name: "open_url", input: ["url": "https://www.youtube.com/results?search_query=lofi"])) != nil)
    }
    @Test func typedLineBreakInAChatAsksUnlessSendingWasAsked() {
        let slack = GateContext(label: "Message", host: "app.slack.com")
        #expect(Gate.check(.type("hi team\n"), slack, request: "write hi team in general") != .allow)
        #expect(Gate.check(.type("hi team\n"), slack, request: "tell me what is new") != .allow)
        #expect(Gate.check(.type("hi team\n"), slack, request: "send hi team to general") == .allow)
        #expect(Gate.check(.type("line one\nline two"), GateContext(host: "mail.google.com"), request: "write an email") == .allow)
    }
    @Test func askingIsNotSending() {
        #expect(!PlanLine.asksToSend("search for flights"))
        #expect(!PlanLine.asksToSend("tell me the weather"))
        #expect(PlanLine.asksToSend("reply to Bob saying yes"))
        #expect(PlanLine.asksToSend("send it"))
        #expect(!PlanLine.asksToSend("don't send it"))
    }
    @Test func aStrokeOverARiskyButtonAsks() {
        #expect(Gate.check(.stroke([CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 2)]), GateContext(label: "Delete account"), request: "draw a cat") != .allow)
        #expect(Gate.check(.stroke([CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 2)]), GateContext(label: "Canvas"), request: "draw a cat") == .allow)
    }
    @Test func nextIsNotPageDown() {
        #expect((try? Keys.parse("next")) == nil)
        #expect((try? Keys.parse("pagedown")) != nil)
    }
}

@Suite struct LaunchAuditMoreTests {
    @Test func aTremorInPlaceDoesNotTakeOverWhenRelaxed() {
        var t = Takeover(.relaxed)
        var took = false
        for i in 0..<200 { took = took || t.moves(dx: i % 2 == 0 ? 30 : -30, dy: 0, at: Double(i) * 0.01) }
        #expect(!took)
        var g = Takeover(.relaxed)
        var grabbed = false
        for i in 0..<30 { grabbed = grabbed || g.moves(dx: 20, dy: 0, at: Double(i) * 0.01) }
        #expect(grabbed)
    }
    @Test func outOfCreditIsKnown() {
        #expect(Trouble.outOfCredit("You exceeded your current quota, please check your plan and billing details"))
        #expect(!Trouble.outOfCredit("Rate limit reached for requests"))
    }
}

@Suite struct LaunchAuditCloseTests {
    @Test func commandWAsksUnlessClosingWasAsked() {
        #expect(Gate.check(.key("cmd+w", times: 1), GateContext(), request: "read this page") != .allow)
        #expect(Gate.check(.key("cmd+w", times: 1), GateContext(), request: "close this tab") == .allow)
    }
}
