import CoreGraphics
import Foundation
import Testing
@testable import SlipstreamCore

// Cases taken from Freefall's tests (test_brain, test_planner_repeats, test_coordinates, test_draw, test_companion,
// test_task_failure_messages, test_voice_*, test_stale_voice, test_issue264_ptt, test_issue86_background_done,
// test_refused_retry_asks_again) and its Swift ClientTests / CoreTests, kept to what a core function can answer.
// MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.
@Suite(.serialized) struct ParityBTests {
    private func throwsError(_ f: () throws -> Any) -> Bool { (try? f()) == nil }

    // MARK: stuck / repeats (test_brain, test_planner_repeats)
    @Test func repeatsTable() {
        // (actions, screen changed) per turn -> verdicts. A turn that only looks or waits neither repeats nor resets.
        typealias V = Repeats.Verdict
        let cases: [(String, [(String, Bool)], [V])] = [
            ("same click, screen keeps changing, is never stuck", [("click 1", true), ("click 1", true), ("click 1", true), ("click 1", true)], [.fine, .fine, .fine, .fine]),
            ("same click once the screen stops changing: warn then stuck", [("click 1", false), ("click 1", false), ("click 1", false)], [.fine, .warn, .stuck]),
            ("something different after the warning continues, and counts afresh", [("a", false), ("a", false), ("b", false), ("b", false), ("b", false)], [.fine, .warn, .fine, .warn, .stuck]),
            ("scrolling that changes nothing is stuck", [("scroll down", false), ("scroll down", false), ("scroll down", false)], [.fine, .warn, .stuck]),
            ("a look-only turn between repeats does not reset them", [("a", false), ("", false), ("a", false), ("", false), ("a", false)], [.fine, .fine, .warn, .fine, .stuck]),
            ("a change in the middle restarts the count", [("a", false), ("a", false), ("a", true), ("a", false)], [.fine, .warn, .fine, .warn]),
        ]
        for (why, turns, want) in cases {
            var r = Repeats()
            #expect(turns.map { r.after($0.0, changed: $0.1) } == want, "\(why)")
        }
    }

    // MARK: coordinates (test_coordinates, test_draw "grid" cases)
    @Test func screenMapEdgesAndSecondDisplay() throws {
        let main = ScreenMap(image: CGSize(width: 1280, height: 800), display: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let left = ScreenMap(image: CGSize(width: 1280, height: 720), display: CGRect(x: -1920, y: -200, width: 1920, height: 1080))
        #expect(try main.toScreen(.zero) == .zero)
        #expect(try main.toScreen(CGPoint(x: 1280, y: 800)) == CGPoint(x: 1439, y: 899))   // never one past the last pixel
        #expect(try main.toScreen(CGPoint(x: 640, y: 400)) == CGPoint(x: 720, y: 450))
        #expect(try left.toScreen(.zero) == CGPoint(x: -1920, y: -200))
        #expect(try left.toScreen(CGPoint(x: 640, y: 360)) == CGPoint(x: -960, y: 340))
        for p in [CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 1281, y: 5), CGPoint(x: 5, y: 801)] {
            #expect(throwsError { try main.toScreen(p) }, "\(p)")
        }
        for p in [CGPoint(x: 10, y: 10), CGPoint(x: 1279, y: 799), CGPoint(x: 333, y: 444)] { let back = main.toImage(try main.toScreen(p)); #expect(abs(back.x - p.x) <= 1 && abs(back.y - p.y) <= 1) }
        #expect(ScreenMap.imageSize(for: CGSize(width: 3024, height: 1964)) == CGSize(width: 1280, height: 831))
        #expect(ScreenMap.imageSize(for: CGSize(width: 1000, height: 600)) == CGSize(width: 1000, height: 600), "small screens are never enlarged")
        #expect(ScreenMap.imageSize(for: CGSize(width: 1080, height: 1920)).height == 1280, "a portrait display is limited on its long side")
    }
    @Test func aNonNumberPointIsRefusedNotFatal() {
        let m = ScreenMap(image: CGSize(width: 1280, height: 800), display: CGRect(x: 0, y: 0, width: 1440, height: 900))
        for p in [CGPoint(x: CGFloat.nan, y: 3), CGPoint(x: CGFloat.infinity, y: 3)] { #expect(throwsError { try m.toScreen(p) }) }
    }
    @Test func drawingsAreCheckedLikeFreefalls() throws {
        // test_draw::test_lines_are_checked, test_coordinates::test_grid_line_with_both_ends_in_one_pixel_is_rejected
        for (kind, n) in [("line", [5.0, 5, 5, 5]), ("arrow", [100, 100, 100, 100]), ("path", [7, 7, 7, 7]), ("circle", [5, 5, 0]), ("circle", [5, 5, -3]), ("box", [5, 5, 0, 9]), ("line", [1, 2, 3]), ("path", [1, 2, 3]),
                          ("path", [1, 2]), ("heart", [1, 2, 3, 4]), ("line", [1, 2, .infinity, 4]), ("line", [1, 2, .nan, 4]), ("line", [1, 2, 3, 200_000])] as [(String, [Double])] {
            #expect(throwsError { try Sketch(name: "s", kind: kind, numbers: n) }, "\(kind) \(n) should be refused")
        }
        for (kind, n) in [("line", [0.0, 0, 1280, 800]), ("circle", [640, 400, 20]), ("box", [10, 10, 5, 5]), ("path", [0, 0, 5, 5, 9, 1])] as [(String, [Double])] { _ = try Sketch(name: "s", kind: kind, numbers: n) }
        let m = ScreenMap(image: CGSize(width: 1000, height: 500), display: CGRect(x: 100, y: 50, width: 2000, height: 1000))
        let s = try Sketch(name: "c", kind: "circle", numbers: [500, 250, 10]).onScreen(m)
        #expect(s.points == [CGPoint(x: 1100, y: 550)] && s.radius == 20)
    }

    // MARK: text that gets drawn or typed (test_draw, test_companion)
    @Test func drawnTextIsPlainAndBounded() throws {
        // test_draw::test_answer_and_card_links_become_plain_text, test_companion::test_insert_strips_control_and_format_characters
        func written(_ line: String) -> String? { if case .write(_, let t)? = try? PlanLine.parse(line) { return t }; return nil }
        #expect(written("write a see [the docs](https://evil.example/x) now") == "see the docs now", "a link must show as plain words")
        #expect(written("write a go to https://evil.example/login") != nil)
        #expect(written("write a hel\u{200B}lo\u{202E} there\u{7}") == "hello there", "zero-width, bidi and control marks never reach the screen")
        #expect(written(String(format: "write a %@", String(repeating: "x", count: 900)))?.count == 300)
        for bad in ["color red", "color #12345", "color #12345678", "color #GGGGGG", "color"] { #expect(throwsError { try PlanLine.parse(bad) as Any }, Comment(rawValue: bad)) }
        #expect((try PlanLine.parse("color #FFAA00")) == .color("#FFAA00"))
    }
    @Test func typedTextLosesInvisibleControls() throws {
        for s in ["hel\u{200B}lo", "a\u{202E}b", "tab\u{7}bell", "\u{FEFF}start"] {
            guard case .type(let t)? = try? ActionParser.parse(toolset: "computer", name: "type", input: ["text": s]) else { Issue.record("not parsed: \(s)"); continue }
            #expect(!t.unicodeScalars.contains { [0x200B, 0x202E, 0x07, 0xFEFF].contains($0.value) }, "typed text kept an invisible mark: \(s.debugDescription)")
        }
    }
    @Test func drawnWordsNeverAskForASecret() {
        for t in ["Enter your password here", "Type the PIN code", "paste your API key", "your passphrase?"] { #expect(Risk.asksForSecret(t), Comment(rawValue: t)) }
        for t in ["Click Save", "Search field", "Your profile name"] { #expect(!Risk.asksForSecret(t), Comment(rawValue: t)) }
    }

    // MARK: memory (test_companion)
    @Test func memoryIsGroundedValidatedAndPrivate() throws {
        #expect(try PlanLine.parse("remember") == nil && PlanLine.parse("remember   ") == nil)
        if case .remember(let f)? = try PlanLine.parse("remember " + String(repeating: "y", count: 500)) { #expect(f.count == 160) } else { Issue.record("remember did not parse") }
        let cases: [(String, String, Bool)] = [("my sister is Anna", "remember my sister is Anna", true),
                                               ("my boss is Zorblax", "call my mom", false),                       // invented name
                                               ("my site is @brandnew", "open my profile", false),                // invented handle
                                               ("I prefer dark mode", "I prefer dark mode please", true)]
        for (fact, said, ok) in cases { #expect(PlanLine.grounded(fact, in: said) == ok, "\(fact)") }
        #expect(PlanLine.mayRemember("remember I like jazz", afterQuestion: false) && !PlanLine.mayRemember("open safari", afterQuestion: false) && PlanLine.mayRemember("anna", afterQuestion: true))
        // Screen text must not be able to write memory: only the user's own words or a question the app asked.
        #expect(!PlanLine.mayRemember("summarise this page", afterQuestion: false))
        #expect(Secrets.mentions("my password is hunter2") && Secrets.scrub("key sk-abcdefgh12345678 end") == "key end")
    }

    // MARK: failures shown to the user (test_task_failure_messages)
    @Test func aSecretInAnErrorNeverReachesThePill() {
        // test_planner_proxy_error_hides_the_password
        for (said, secret) in [("Incorrect API key provided: sk-proj-AbCdEf1234567890", "sk-proj-AbCdEf1234567890"),
                               ("bad Authorization: Bearer abcdef1234567890abcdef", "abcdef1234567890abcdef")] {
            #expect(!Secrets.scrub(said).contains(secret), "\(said)")
        }
    }

    // MARK: voice (test_stale_voice, test_voice_partial_cancel, test_issue264_ptt, test_voice_decision_errors, test_refused_retry_asks_again)
    @Test func aLatePartialCannotRunAgainAfterTheFinal() {
        var t = Talk()
        let said = "open notes"
        let first = t.finish(said, frontApp: "Finder", page: nil)
        #expect(first == ["open notes"])
        #expect(t.finish(said, frontApp: "Finder", page: nil).isEmpty, "the same words twice never run twice")
        #expect(t.ready(said + " ", quiet: 5, frontApp: "Finder", page: nil) == nil)
        // A fresh utterance after it still starts early.
        var u = Talk()
        #expect(u.ready("open notes", quiet: 1, frontApp: nil, page: nil) == "open notes")
        #expect(u.ready("open notes and open safari", quiet: 1, frontApp: nil, page: nil) == "open safari")
        #expect(u.finish("open notes and open safari", frontApp: nil, page: nil).isEmpty)
    }
    @Test func silenceAndBackgroundChatterAreNoRequest() {
        // (A lone "um" does become a request: Slipstream leaves overheard talk to the model's `ignore` line, so it is not asserted here.)
        for s in ["", "   ", ",", "..."] { var t = Talk(); #expect(t.finish(s, frontApp: nil, page: nil).isEmpty, "\(s.debugDescription) must not start a task") }
        for s in ["", "the", "and"] { #expect(Talk().pending(s) == nil) }
        #expect(!Talk.meansStop("") && !Talk.endsListening(""))
    }
    @Test func answersToAQuestion() {
        let cases: [(String, Talk.Reply)] = [("yes", .yes), ("yeah go ahead", .yes), ("Yes please", .yes), ("no", .no), ("nope", .no), ("don't", .no), ("no thanks", .no), ("not now", .no), ("cancel", .no),
                                             ("no, I changed my mind about everything", .other), ("maybe", .other), ("yes and also open safari", .other), ("", .other), ("what", .other), ("never mind", .no)]
        for (s, want) in cases { #expect(Talk.reply(s, room: false) == want, "\(s.debugDescription)") }
        #expect(Talk.reply("yes", room: true) == .other, "a lone yes in an open room is not enough")
        #expect(Talk.reply("yes please", room: true) == .yes)
        #expect(Talk.reply("no", room: true) == .no, "a no always counts")
    }

    // MARK: background (test_issue86_background_done)
    @Test func theFrontAppCheckStaysQuietWhenItCannotKnow() {
        func look(_ app: String) -> Look { Look(app: app, host: nil, title: "t", fingerprint: 1) }
        // "done" after open passes when the app is in front, even by another spelling, and is refused when another app is in front.
        #expect(Check.problem(after: .openApp("Notes"), before: look("Finder"), now: look("Notes")) == nil)
        #expect(Check.problem(after: .openApp("Visual Studio Code"), before: look("Finder"), now: look("Code")) == nil)
        #expect(Check.problem(after: .openApp("Notes"), before: look("Finder"), now: look("Safari")) != nil)
        // The front app unknown (empty): no reason to doubt.
        #expect(Check.problem(after: .openApp("Notes"), before: look("Finder"), now: look("")) == nil, "an unknown front app is not a failed open")
    }
    @Test func inTheBackgroundWordsAreTakenOutOnlyWhenTheyMeanIt() {
        let cases: [(String, String?, Bool)] = [("open notes in the background", "open notes", true), ("in the background, open notes", "open notes", true), ("open notes in background", "open notes", true), ("make the background blue", nil, false), ("set a picture as the background", nil, false), ("in the background", nil, false)]
        for (said, task, behind) in cases {
            let r = Quick.behind(said)
            #expect(r.behind == behind && (task == nil || r.task == task), "\(said)")
        }
    }

    // MARK: control numbers go stale (test_elements::test_stale_element_result_replans_on_a_newer_frame)
    @Test func whatMovesTheScreenInvalidatesElementNumbers() {
        for a in [Action.raise(pid: 1, app: "A", title: "t"), .openApp("A"), .openURL("https://a.com", app: nil), .visit("https://a.com"), .openFile("a", app: nil), .scroll(.down, amount: 3, at: nil, modifiers: []),
                  .key("return", times: 1), .key("cmd+return", times: 1), .closeWindow] { #expect(PlanLine.moves(a) == (a != .closeWindow), "\(a)") }
        for a in [Action.key("cmd+c", times: 1), .type("hi"), .click(.left, count: 1, at: nil, modifiers: []), .pressElement(2), .select("x", which: 1)] { #expect(!PlanLine.moves(a), "\(a)") }
        #expect(PlanLine.show(1, "x").needsFreshLook && PlanLine.explain("x").needsFreshLook && !PlanLine.look.needsFreshLook)
    }

    // MARK: a question ends the run (test_brain)
    @Test func aQuestionToTheUserEndsThePlanInsteadOfSkippingTheCheck() {
        #expect(!PlanLine.plain(["open_app Notes", "done Which note do you want?"]))
        #expect(PlanLine.plain(["open_app Notes", "done Opened Notes"]))
        #expect(!PlanLine.plain(["open_app Notes", "key return", "type hello", "done Typed"]), "typing is never plain")
        #expect(!PlanLine.plain(["done Hi"]), "a lone done has nothing to skip")
        #expect(!PlanLine.plain(["open_app Notes", "this is not a line", "done ok"]))
    }

    @Test func troubleSaysWhatToDo() {
        for (code, detail, has) in [(401, "invalid x-api-key", "key"), (400, "Your credit balance is too low", "credit"), (402, "", "credit"), (429, "rate", "moment"), (529, "overloaded", "trouble"), (500, "", "trouble"), (404, "model", "Settings")] {
            let t = Trouble.http(code, name: "Claude", detail: detail)
            #expect(t.contains(has) && t.contains("Claude") && !t.contains("\(code)"), "\(code): \(t)")
        }
        #expect(!Trouble.http(400, name: "X", detail: "bad sk-proj-AbCdEf1234567890").contains("AbCdEf"))
        #expect(Trouble.network(.notConnectedToInternet, name: "Claude") == "No internet connection" && Trouble.network(.timedOut, name: "Claude").contains("too long"))
    }
    @Test func emojiAndOtherScriptsSurviveCleaning() {
        for s in ["\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} hi", "\u{928}\u{92E}\u{938}\u{94D}\u{200D}\u{924}\u{947}", "a\n\tb", "caf\u{E9}"] { #expect(Plain.visible(s) == s) }
        #expect(Plain.label("see [this](https://a.test/x_(y)) and [2] (3)") == "see this and [2] (3)")
    }
}
