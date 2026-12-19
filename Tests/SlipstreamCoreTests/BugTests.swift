import Foundation
import Testing
@testable import SlipstreamCore

@Suite struct BugTests {
    let home = "/Users/ana"
    @Test func writesAFileInOneLine() throws {
        #expect(try PlanLine.parse(#"write_file ~/Desktop/trip/a.html | <p>Hi | you</p>\n<p>x</p>"#) == .action(.writeFile("~/Desktop/trip/a.html", text: "<p>Hi | you</p>\n<p>x</p>")))
        #expect(try PlanLine.parse(#"write_file ~/a.py | print("a\\n")"#) == .action(.writeFile("~/a.py", text: #"print("a\n")"#)))
        #expect(try PlanLine.parse("write_file ~/Desktop/empty.txt") == .action(.writeFile("~/Desktop/empty.txt", text: "")))
    }
    @Test func notesMayUseEitherLineBreak() throws {
        #expect(try PlanLine.parse(#"write list Milk\nEggs / Bread"#) == .write("list", "Milk\nEggs\nBread"))
    }
    @Test func tellsStopFromARequest() {
        for s in ["stop", "Stop it.", "cancel that", "never mind", "wait"] { #expect(Talk.meansStop(s), "\(s)") }
        for s in ["stop music", "cancel my meeting", "wait a second", "stop the video"] { #expect(!Talk.meansStop(s), "\(s)") }
    }
    @Test func knowsASiteByItsName() {
        func at(_ host: String) -> Look { Look(app: "Safari", host: host, title: "x", fingerprint: 1) }
        func wrong(_ url: String, _ host: String) -> String? { Check.problem(after: .openURL(url, app: nil), before: at("a.test"), now: at(host)) }
        #expect(wrong("https://www.google.com/search?q=x", "www.google.co.in") == nil)
        #expect(wrong("https://youtu.be/abc", "www.youtube.com") == nil)
        #expect(wrong("https://www.netflix.com", "www.youtube.com") != nil)
    }
    @Test func waitsForWholeWords() throws {
        #expect(Target.names("OK", "ok") && Target.names("Skip Ad", "skip") && !Target.names("Book now", "ok") && !Target.names("Cookies", "ok"))
        let keys = try ["ctrl+j", "Return", "cmd+j"].map { Keys.submits(try Keys.parse($0)) }
        #expect(keys == [true, true, false])
    }
    @Test func onlyPlainPlansSkipTheThinking() {
        #expect(PlanLine.plain(["open_app Safari", "", "done Opened"]) && PlanLine.plain(["press 4", "done Playing"]))
        for p in [["look"], ["done Which one?"], ["press 4", "next"], ["make_folder ~/x", "done Made"], ["watch a dot", "done Watching"], ["open_app Safari"], ["I will open it", "open_app Safari", "done"], ["quit_app Mail", "done Closed"]] { #expect(!PlanLine.plain(p), "\(p)") }
    }
    @Test func waitsForTheRestOfASentence() {
        for s in ["make a new", "now write", "can you open", "i want a chart about"] { var t = Talk(); #expect(t.ready(s, quiet: 1.3, frontApp: nil, page: nil) == nil, "\(s)") }
        var t = Talk(); #expect(t.ready("make a new flow chart", quiet: 1.2, frontApp: nil, page: nil) == "make a new flow chart")
    }
    @Test func dropsThinkingWithThePicturesItSaw() throws {
        let old: [[String: Any]] = [["role": "assistant", "content": [["type": "thinking", "thinking": "", "signature": "sig"], ["type": "tool_use", "id": "1", "name": "click"]]],
                                    ["role": "assistant", "content": [["type": "thinking", "thinking": "", "signature": "sig"]]]]
        let new = History.light(old).map { ($0["content"] as? [[String: Any]])?.compactMap { $0["type"] as? String } ?? [] }
        #expect(new == [["tool_use"], ["text"]])
    }
    // Cases from Freefall's test_planner_repeats.py and ClientTests clickStack tests (MIT).
    @Test func warnsOnceThenStopsWhenRepeatingItself() {
        var r = Repeats()
        #expect(r.after("click 5 5", changed: false) == .fine && r.after("click 5 5", changed: false) == .warn && r.after("click 5 5", changed: false) == .stuck)
        var next = Repeats()   // the same Next button, but the page moves on
        for _ in 0..<5 { #expect(next.after("click next", changed: true) == .fine) }
        var mixed = Repeats()
        #expect(mixed.after("a", changed: false) == .fine && mixed.after("b", changed: false) == .fine && mixed.after("a", changed: false) == .fine)
        var pause = Repeats()
        #expect(pause.after("a", changed: false) == .fine && pause.after("", changed: false) == .fine && pause.after("a", changed: false) == .warn)
    }
    @Test func noticesAWindowThatSlidIn() {
        func row(_ id: Int, _ owner: Int, _ f: [CGFloat], alpha: Double = 1) -> [String: Any] { ["kCGWindowNumber": NSNumber(value: id), "kCGWindowOwnerPID": NSNumber(value: owner), "kCGWindowAlpha": NSNumber(value: alpha), "kCGWindowBounds": ["X": f[0], "Y": f[1], "Width": f[2], "Height": f[3]]] }
        let page = row(1, 10, [0, 0, 800, 600]), banner = row(2, 99, [600, 0, 200, 80])
        let before = WindowStack(rows: [page], own: 7)
        #expect(WindowStack(rows: [banner, page], own: 7).covered(CGPoint(x: 700, y: 40), since: before))
        #expect(!WindowStack(rows: [banner, page], own: 7).covered(CGPoint(x: 100, y: 300), since: before))
        #expect(!WindowStack(rows: [row(2, 99, [600, 0, 200, 80], alpha: 0), page], own: 7).covered(CGPoint(x: 700, y: 40), since: before))
        #expect(!WindowStack(rows: [row(3, 7, [0, 0, 800, 600]), page], own: 7).covered(CGPoint(x: 700, y: 40), since: before))
    }
    @Test func doesNotAcceptAnEmptyAnswerFromAQuickLook() {
        #expect(PlanLine.comesUpEmpty("No birthplace shown on this page.") && PlanLine.comesUpEmpty("Results don\u{2019}t say which are vegetarian") && !PlanLine.comesUpEmpty("Born in Ulm, 1879") && !PlanLine.comesUpEmpty("Which site do you mean?"))
        #expect(PlanLine.asksSomething("where was he born") && !PlanLine.asksSomething("don't send it"))
    }
    @Test func sendsOnlyWhenToldTo() {
        for s in ["write hello and send it", "ask chatgpt what is the capital of peru", "tell sam i am late", "reply yes"] { #expect(PlanLine.mentionsSending(s), "\(s)") }
        for s in ["hello, how are you?", "in a ChatGPT message panel, how are you?", "write hello there", "write hi but don't send it", "Now write them you"] { #expect(!PlanLine.mentionsSending(s), "\(s)") }
    }
    @Test func showsFiltersInAnAddressButNoSecrets() {
        func a(_ s: String) -> String? { URL(string: s).flatMap(Page.address) }
        #expect(a("https://stay.test/s/Las-Vegas/homes?checkin=2026-12-26&min_bedrooms=3&price_max=300") == "https://stay.test/s/Las-Vegas/homes?checkin=2026-12-26&min_bedrooms=3&price_max=300")
        #expect(a("https://me:pw@x.test/a?q=tea&access_token=abc123&session_id=9&utm_source=z#frag") == "https://x.test/a?q=tea")
        #expect(a("https://x.test/a?id=sk-proj-AbC123dEf456GhI789jKl0&page=2") == "https://x.test/a?page=2" && a("file:///Users/ana/x") == nil)
    }
    @Test func readsAPageWithoutABrowser() {
        let html = "<html><head><title>x</title><style>p{}</style></head><body><h1>Our&nbsp;menu</h1><script>var a='<p>no</p>'</script><p>Kutchi dabeli <b>$7.50</b></p><ul><li>Vada &amp; pav</li></ul><a class='x' href='/order?id=2'>Order <i>here</i></a><!-- hidden --><table><tr><td>A</td><td>B</td></tr></table>&#8364;5</body></html>"
        let l = Page.lines(html: html, base: URL(string: "https://cafe.test/menu"))
        #expect(l == ["Our menu", "Kutchi dabeli $7.50", "Vada & pav", "[Order here](https://cafe.test/order?id=2)", "A B", "\u{20AC}5"])
        for bad in ["http://localhost/x", "http://127.0.0.1:80/", "http://192.168.1.1/", "file:///etc/hosts", "http://printer.local/", "http://me:pw@x.test/", "http://[::1]/", "http://router/"] { #expect(Page.mayFetch(bad) == nil, "\(bad)") }
        #expect(Page.mayFetch("https://en.wikipedia.org/wiki/Pune") != nil)
    }
    @Test func findsAnyOfSeveralWords() {
        let menu = ["Tea 2", "a", "b", "c", "d", "Sweet lassi 6.50", "e", "f", "g", "h", "Thali 9"]
        #expect(Page.excerpt(menu, find: "lassi, price").contains("Sweet lassi") && Page.excerpt(menu, find: "mango lassi").contains("Sweet lassi") && Page.excerpt(menu, find: "pizza").contains("nowhere"))
        #expect(!Page.excerpt(menu, find: "thali").contains("Tea"))
    }
    @Test func asksBeforeTheRedButtonOfAWindow() {
        #expect(Gate.check(.pressElement(1), .init(label: Gate.closeWindow), request: "click the red circle") == .confirm("Close this window") && Gate.check(.pressElement(1), .init(label: Gate.closeWindow), request: "close this window") == .allow)
    }
    @Test func hearsInTheBackground() {
        #expect(Quick.behind("find cheap flights in the background") == ("find cheap flights", true) && Quick.behind("In the background, open my notes") == ("open my notes", true))
        for s in ["open youtube", "make the background blue", "remove the picture in the background", "play music in the background"] { #expect(Quick.behind(s) == (s, false), "\(s)") }
    }
    // Freefall's ClientTests: what editors do to inserted text.
    @Test func knowsWhetherTextLanded() {
        #expect(Inserted.check("hi", before: "\n", after: "hi\n", more: false) && Inserted.check("see you", before: "", after: "see\u{A0}you", more: false))
        #expect(!Inserted.check("hi", before: "hi", after: "hi", more: false) && !Inserted.check("hi", before: "hi there", after: "hi there!", more: true) && Inserted.check("hi", before: "hi", after: "hihi", more: true) && !Inserted.check("", before: "a", after: "ab", more: false))
    }
    @Test func sendsOnlyTheNewestPicturesWhereFewAreAllowed() {
        let pic = { (d: String) -> [String: Any] in ["role": "user", "content": [["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": d]]]] }
        let body: [String: Any] = ["model": "m", "messages": ["A", "B", "C", "D", "E"].map(pic)]
        func sent(_ id: String) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: Providers.translate(body, for: Providers.named(id)), options: .withoutEscapingSlashes), as: UTF8.self) }
        #expect(!sent("groq").contains("base64,B") && sent("groq").contains("base64,C") && sent("groq").contains("base64,E") && sent("openai").contains("base64,A"))
    }
    @Test func knowsWhereReturnSends() {
        #expect(!Gate.returnSends(host: "mail.google.com", app: "com.google.chrome") && !Gate.returnSends(host: nil, app: "com.apple.mail") && Gate.returnSends(host: "chatgpt.com", app: "com.google.chrome"))
        #expect(Gate.check(.type("Hi\n\nBye"), .init(bundleID: "com.apple.mail")) == .allow)
        #expect(try! PlanLine.parse(#"type One.\n\nTwo."#) == .action(.type("One.\n\nTwo.")))
    }
    @Test func takesASpokenAnswer() {
        for s in ["yes do it", "go ahead", "ok send it", "yeah allow it"] { #expect(Talk.reply(s, room: true) == .yes, "\(s)") }
        for s in ["no", "don't send", "do not send", "cancel that"] { #expect(Talk.reply(s, room: true) == .no, "\(s)") }
        for s in ["yes", "do not send, just add it at the top", "open my notes", "mom said yes to dinner"] { #expect(Talk.reply(s, room: true) == .other, "\(s)") }
        #expect(Talk.reply("yes", room: false) == .yes)
    }
    @Test func joinsATextSpreadOverLines() {
        var j = LineJoiner(), out: [String] = []
        for l in ["open_app X", "paste flowchart TD", "    A --> B", "B --> C", "key shift+1", "done Made"] { out += j.feed(l) }
        out += j.flush()
        #expect(out == ["open_app X", #"paste flowchart TD\n    A --> B\nB --> C"#, "key shift+1", "done Made"])
    }
    @Test func pastesSeveralLines() throws {
        #expect(try PlanLine.parse(#"paste flowchart TD\nA[Start] --> B[End]"#) == .action(.paste("flowchart TD\nA[Start] --> B[End]")))
        #expect(Gate.check(.paste("rm x\n"), .init(bundleID: "com.apple.Terminal")) != .allow && Gate.check(.paste("x"), .init(secureField: true)) != .allow)
    }
    @Test func neverReplacesOrHidesAFile() {
        #expect(Gate.check(.writeFile("/Users/ana/a.txt", text: "x"), .init(exists: true)) == .confirm("Replace a.txt"))
        #expect(Gate.check(.writeFile("/Users/ana/a.txt", text: "x"), .init()) == .allow)
        #expect(Files.mayWrite("/Users/ana/Desktop/a.txt", home: home))
        for bad in ["/Users/ana/.zshrc", "/Users/ana/.ssh/config", "/Users/ana/Library/LaunchAgents/x.plist", "/Users/ana/library/x", "/Users/ana/work/.git/hooks/x", "/etc/x", "/Users/ana"] { #expect(!Files.mayWrite(bad, home: home), "\(bad)") }
    }
    @Test func findsAMisheardName() {
        #expect(Files.near("tasting", in: ["testing", "photos", "trip"]) == "testing")
        #expect(Files.near("budgit", in: ["budget.xlsx", "photos"]) == "budget.xlsx")
        #expect(Files.near("testing", in: ["tasting", "resting"]) == nil)
        #expect(Files.near("photos", in: ["trip", "music"]) == nil)
        #expect(Files.near("cat", in: ["car"]) == nil)
    }
    @Test func dropsOldPictures() throws {
        let old: [[String: Any]] = [
            ["role": "user", "content": [["type": "text", "text": "open it"], ["type": "text", "text": "<screen_elements app=\"x\">"], ["type": "image", "source": ["data": "AAAA"]]]],
            ["role": "assistant", "content": [["type": "tool_use", "id": "1", "name": "click"]]],
            ["role": "user", "content": [["type": "tool_result", "tool_use_id": "1", "content": [["type": "image", "source": ["data": "BBBB"]]]]]],
        ]
        let s = String(decoding: try JSONSerialization.data(withJSONObject: History.light(old), options: .withoutEscapingSlashes), as: UTF8.self)
        #expect(!s.contains("AAAA") && !s.contains("BBBB") && !s.contains("<screen_elements"))
        #expect(s.contains("open it") && s.contains("tool_use_id") && s.contains("click"))
    }
}
