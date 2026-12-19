import Testing
@testable import SlipstreamCore

@Suite struct CheckTests {
    let a = Look(app: "Safari", host: "www.shop.com", title: "Shop", fingerprint: 1)
    func b(_ f: (inout Look) -> Void) -> Look { var x = a; f(&x); return x }
    @Test func noticesWhenNothingHappened() {
        #expect(Check.problem(after: .pressElement(3), before: a, now: a) == "nothing on screen changed")
        #expect(Check.problem(after: .pressElement(3), before: a, now: b { $0.fingerprint = 2 }) == nil)
        #expect(Check.problem(after: .key("Return", times: 1), before: a, now: a) != nil)
        #expect(Check.problem(after: .key("cmd+c", times: 1), before: a, now: a) == nil)
        #expect(Check.problem(after: .scroll(.down, amount: 3, at: nil, modifiers: []), before: a, now: a) == nil)
    }
    @Test func noticesTheWrongPlace() {
        #expect(Check.problem(after: .visit("https://shop.com/x"), before: a, now: b { $0.fingerprint = 2 }) == nil)
        #expect(Check.problem(after: .visit("https://shop.com/x"), before: a, now: b { $0.host = "login.other.com" })?.contains("login.other.com") == true)
        #expect(Check.problem(after: .visit("https://shop.com/x"), before: a, now: b { $0.title = "404 Not Found" })?.contains("error") == true)
        #expect(Check.problem(after: .openApp("chrome"), before: a, now: b { $0.app = "Google Chrome" }) == nil)
        #expect(Check.problem(after: .openApp("Notes"), before: a, now: a) == "Safari is in front, not Notes")
    }
    @Test func waitsForAPageToLoad() {
        let v = Action.visit("https://game.io")
        #expect(Check.loading(after: v, b { $0.host = nil }))
        #expect(Check.loading(after: v, b { $0.host = "game.io"; $0.title = "" }))
        #expect(Check.loading(after: v, b { $0.host = "game.io"; $0.title = "game.io/" }))
        #expect(!Check.loading(after: v, b { $0.host = "game.io"; $0.title = "Free drawing game" }))
        #expect(!Check.loading(after: .pressElement(3), a))
    }
    @Test func readsABrowserErrorPage() {
        #expect(Check.browserError(["scribble.io", "This site can\u{2019}t be reached", "DNS_PROBE_FINISHED_NXDOMAIN"]) != nil)
        #expect(Check.browserError(["Safari can\u{2019}t find the server."]) != nil)
        #expect(Check.browserError(["Play!", "Create Private Room"]) == nil)
    }
    @Test func noticesLostLetters() {
        #expect(Check.holds("Ada Lovelace", "ada lovelace") && Check.holds("(555) 010-2030", "5550102030"))
        #expect(!Check.holds("a Lovelace", "Ada Lovelace") && !Check.holds("", "Ada"))
    }
}
