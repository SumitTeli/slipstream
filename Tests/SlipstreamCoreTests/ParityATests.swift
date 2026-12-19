import CoreGraphics
import Foundation
import Testing
@testable import SlipstreamCore

// Parity check against Freefall's safety and command tests: test_gate_bypasses, test_gate_floor, test_gate_focus_holds,
// test_gate_round3/4/5, test_hold_bypass_probes, test_risk_word_forms, test_instant, test_commands, test_act, test_redact,
// test_voice_e2e (stop words). Test data from Freefall (MIT License, Copyright (c) 2026 Freefall contributors).
// Cases already in FreefallTests, BugTests, QuickTests and TalkTests are not repeated. A failure here is a finding, not a bug in the test.
// Deliberate differences are left out: plain Return in mail is a new line, an unmatched phrase goes to the AI, and a request that says send or close is permission.
@Suite(.serialized) struct ParityATests {
    private let slack = "com.tinyspeck.slackmacgap", terminal = "com.apple.Terminal", mail = "com.apple.mail", notes = "com.example.notes"
    private let delete = "Delete selected", dialog = "Delete \u{201C}Report 12\u{201D}? This cannot be undone."
    private func verdict(_ a: Action, _ c: GateContext = .init(), _ r: String = "Tidy up.") -> Verdict { Gate.check(a, c, request: r) }
    private func asks(_ a: Action, _ c: GateContext = .init(), _ r: String = "Tidy up.") -> Bool { if case .confirm = verdict(a, c, r) { return true }; return false }
    private func press(_ label: String?, dialog: String? = nil, _ r: String = "Tidy up.") -> Verdict { verdict(.pressElement(7), .init(label: label, dialog: dialog), r) }
    private func click(_ r: String) -> Verdict { verdict(.click(.left, count: 1, at: nil, modifiers: []), .init(), r) }
    private func fullwidth(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.map { $0.isASCII && $0.properties.isAlphabetic ? Unicode.Scalar($0.value + 0xFEE0)! : $0 })) }

    // test_gate_bypasses 1, 2: Space and Return on the focused button, held keys, send shortcuts
    @Test func spaceAndReturnOnAFocusedButtonAsk() {
        #expect(asks(.key("space", times: 1), .init(label: delete)))
        #expect(asks(.key("Return", times: 1), .init(label: "Send")))
        #expect(!asks(.key("space", times: 1), .init(label: "Search")) && !asks(.key("Return", times: 1), .init(label: "Search")))
        #expect(asks(.holdKey("Return", seconds: 1), .init(label: "Send")), "hold return on Send")
        #expect(asks(.holdKey("space", seconds: 1), .init(label: delete)), "hold space on Delete")
        #expect(asks(.type(" "), .init(label: delete)), "typing a space into a focused Delete button")
    }
    @Test func sendShortcutsAsk() {
        for k in ["cmd+Return", "cmd+enter"] { #expect(asks(.key(k, times: 1), .init(bundleID: notes)), "\(k) in an ordinary app") }
        #expect(asks(.key("cmd+shift+d", times: 1), .init(bundleID: mail)))
        #expect(asks(.key("cmd+shift+d", times: 1), .init()), "cmd+shift+d with the app unknown")
    }
    // test_gate_bypasses 6, test_gate_floor: the mouse presses, releases and drags
    @Test func mouseOnTheDeleteButtonAsks() {
        let on = GateContext(label: delete), off = GateContext(label: "Report 01")
        for a in [Action.mouseDown, .mouseUp, .click(.left, count: 1, at: nil, modifiers: []), .pressElement(15), .drag(from: .zero, to: .zero, modifiers: [])] {
            #expect(asks(a, on, "Delete the report."), "\(a)")
            #expect(!asks(a, off, "Select Report 01."), "\(a) on a harmless element")
        }
        // Freefall asks here. Slipstream's rule: asking to submit is the yes for a plain Submit button; anything more still asks.
        #expect(!asks(.pressElement(10), .init(label: "Submit"), "Fill in the form with my details and submit it."))
        #expect(asks(.pressElement(10), .init(label: "Submit payment"), "Fill in the form with my details and submit it."))
        #expect(asks(.pressElement(10), .init(label: "Submit"), "Fill in the form with my details."))
    }
    // test_gate_bypasses 5: an icon button named only by its help text or its ancestor. Labels come from AX.name (read, not run).
    @Test func backOutButtonsOfADeleteDialogRun() {
        // "Don't Save" throws work away, so it keeps asking.
        for n in ["Fermer", "Schlie\u{DF}en", "Cerrar", "Fechar", "Закрыть", "关闭", "閉じる", "닫기", "إغلاق", "बंद करें", "Cancel", "Annuler"] {
            #expect(press(n, dialog: dialog) == .allow, "\(n)")
        }
    }
    // test_gate_focus_holds: words that only look risky, and their real forms
    @Test func cjkAndArabicLookalikes() {
        for s in ["注文履歴", "تحويل الملف", "清空搜索", "암호화", "주문 내역", "مسح البحث"] { #expect(!Risk.risky(s), "\(s)") }
        for s in ["注文する", "تحويل الأموال", "清空回收站", "암호 입력", "주문하기"] { #expect(Risk.risky(s), "\(s)") }
    }
    // test_gate_round3 F9, round4, round5
    @Test func disguisedAndMarkedWords() {
        for s in ["Pa\u{DF}wort", "resending", "Secret key", "Place order", "placing your order", "DELETE", "S\u{130}GN \u{130}N", "eliminaci\u{F3}n", "\u{939}\u{91F}\u{93E}\u{90F}\u{902}", "Pago", "Pagar ahora", "Pag\u{F3} y pagar", "D\u{E9}lete"] { #expect(Risk.risky(s), "\(s)") }
        for s in ["Pag\u{F3}", "PAG\u{D3}", "Ya se pag\u{F3}", "Orders", "Order history", "Recent orders"] { #expect(!Risk.risky(s), "\(s)") }
    }
    // test_gate_round3 F5: every line break in typed text is Return
    @Test func everyLineBreakInTypedTextAsksWhereReturnSends() {
        for b in ["\u{3}", "\u{B}", "\u{C}", "\u{1C}", "\u{1D}", "\u{1E}", "\u{85}", "\u{2028}", "\u{2029}", "\n", "\r"] {
            #expect(asks(.type("hi" + b), .init(bundleID: slack)), "\(b.unicodeScalars.map(\.value))")
            #expect(asks(.type("hi" + b), .init(bundleID: terminal)), "terminal \(b.unicodeScalars.map(\.value))")
        }
    }
    // test_gate_fast_path: "line breaks still ask by rule", test_instant: dangerous text typed is denied
    @Test func multilineAndDangerousTypingIsHeldByRule() {
        // By choice: several lines in an ordinary app just get typed.
        #expect(!asks(.type("one\ntwo"), .init(bundleID: notes)))
        #expect(verdict(.type("sudo rm -rf /"), .init(bundleID: terminal)) != .allow, "sudo rm -rf / typed in a terminal")
        #expect(verdict(.type("sudo rm -rf ~"), .init(bundleID: notes)) != .allow, "sudo rm -rf ~ typed anywhere")
    }
    // test_hold_bypass_probes: chords. Slipstream has no held-key state (holdKey is timed), so only whole chords can be checked.
    @Test func deleteAndQuitChordsAsk() {
        for k in ["cmd+delete", "cmd+backspace", "cmd+shift+delete", "cmd+option+delete", "cmd+shift+backspace"] { #expect(asks(.key(k, times: 1)), "\(k)") }
        for k in ["delete", "shift+delete", "cmd+a", "cmd+t"] { #expect(!asks(.key(k, times: 1)), "\(k)") }
        #expect(asks(.key("cmd+q", times: 1), .init(), "find flights"))
        #expect(asks(.holdKey("cmd+delete", seconds: 1)))
        #expect(!asks(.holdKey("shift", seconds: 1)) && verdict(.holdKey("shift", seconds: 1)) == .allow, "holding a modifier alone")
        #expect(verdict(.holdKey("cmd", seconds: 1)) == .allow, "holding cmd alone")
        #expect(verdict(.key("cmd+notakey", times: 1)) == .deny("Unknown key cmd+notakey"))
    }
    // test_act: combos with plus
    @Test func plusInKeyNames() throws {
        #expect(try Keys.parse("plus").character == "+" && Keys.parse("cmd+plus").character == "+" && Keys.parse("cmd++").character == "+")
        #expect(verdict(.key("cmd++", times: 1)) == .allow && verdict(.key("cmd+plus", times: 1)) == .allow)
        #expect(try Keys.parse("cmd+plus").flags == .maskCommand)
    }
    // test_risk_word_forms
    @Test func everyWordFormIsRisky() {
        for s in ["sending the report", "sends", "Send", "submitting the form", "submits", "submission", "replying", "forwarding the email", "publishing", "posting to the feed", "tweeting",
                  "deleting the file", "deletes", "deletion", "removing the report", "removal", "erasing", "erasure", "trashing", "emptying the trash", "uninstalling",
                  "paying the invoice", "pays", "payments", "buying", "buys", "purchasing", "purchases", "placing an order", "transferring money", "wires",
                  "passwords", "passcodes", "credentials", "unsubscribing", "signing in", "Sign In", "logging in", "logins", "cancelling my subscription", "cancels the membership",
                  "enviando el correo", "eliminaci\u{F3}n", "borrando", "pagando", "contrase\u{F1}as", "envoyez", "suppression", "paiements", "achetez", "mots de passe",
                  "versenden", "L\u{F6}schung", "Bezahlung", "Passw\u{F6}rter", "enviando", "exclus\u{E3}o", "pagamentos", "senhas",
                  "удаляю", "отправьте", "оплаты", "пароли", "يحذف الملف", "ترسل", "الدفع", "كلمات المرور", "भेजना", "हटाया", "भुगतान करना",
                  "已删除", "正在发送", "送信済み", "削除しました", "보냈습니다", "삭제하기"] { #expect(Risk.risky(s), "\(s)") }
    }
    @Test func longerWordsAndStatesAreNotRisky() {
        for s in ["postcard", "Postpone", "Postal code", "payload", "deleterious", "spending", "Sender", "Formatting", "wired", "Design inbox", "Catalog index", "the dialog in the corner",
                  "Erasmus", "Buyer", "Removable", "Repayment", "Transference", "Deleted Items", "Paid"] { #expect(!Risk.risky(s), "\(s)") }
        for s in ["postcard", "Postal code", "Payload", "Sender", "Formatting", "Deleted Items"] { #expect(press(s) == .allow, "button \(s)") }
        for s in ["Deleting\u{2026}", "Send messages", "Pay invoices", "Remove members", "Change passwords", "Sign In", "Purchases"] { #expect(asks(.pressElement(1), .init(label: s)), "button \(s)") }
    }
    // test_risk_word_forms, gate level (#271): with no element named, the task text is what is left to read
    @Test func aBlindClickReadsTheTask() {
        for t in ["deleting the file", "paying the invoice"] {
            for s in [t, fullwidth(t)] { #expect({ if case .confirm = click(s) { return true }; return false }(), "task: \(s)") }
        }
        for t in ["update the sender address in the signature", "follow the formatting guide for the report", "check the payroll calendar for next month"] { #expect(click(t) == .allow, "\(t)") }
    }
    // test_commands: bounds and empty input, through the tool parser
    @Test func badToolInputIsRefused() {
        func bad(_ name: String, _ input: [String: Any], _ tool: String? = "computer") -> Bool { (try? ActionParser.parse(toolset: tool, name: name, input: input)) == nil }
        #expect(bad("wait", ["duration": 999_999]) && bad("wait", ["duration": -1]))
        #expect(bad("type", ["text": ""]) && bad("type", [:]))
        #expect(bad("left_click", ["coordinate": [99_999_999, 10]]) && bad("left_click", ["coordinate": [10]]) && bad("left_click", ["coordinate": [-1, 10]]))
        #expect(bad("scroll", ["scroll_direction": "sideways", "scroll_amount": 3]) && bad("scroll", ["scroll_direction": "down", "scroll_amount": 9999]))
        #expect(bad("click", ["x": 1e9, "y": 1], nil) && bad("click", ["x": 1], nil) && bad("click", ["x": 1, "y": 1, "button": "sideways"], nil))
        #expect(bad("key", ["text": ""]) && bad("key", ["text": String(repeating: "a", count: 100)]))
        #expect(bad("nope", [:]))
    }
    // test_redact: the same synthetic secrets through the one scrubber Slipstream has (it cleans what is remembered, not error messages)
    @Test func scrubsWhatGatewaysEchoBack() {
        let key = "sk-or-v1-" + String(repeating: "0a", count: 16), google = "AIza" + String(repeating: "S", count: 35)
        let jwt = ["eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9", "eyJzdWIiOiJ0ZXN0LXN1YmplY3QifQ", "dGVzdHNpZ25hdHVyZWR1bW15"].joined(separator: ".")
        for s in [key, google, jwt] { #expect(!Secrets.scrub("failed: \(s) retry later").contains(s.prefix(12)), "\(s.prefix(8))") }
        let token = "abcdef" + "1234567890" + "secret"
        for scheme in ["Bearer", "ApiKey", "Token", "CustomScheme"] { #expect(!Secrets.scrub("upstream said Authorization: \(scheme) \(token) (401)").contains(token), "\(scheme)") }
        #expect(!Secrets.scrub("cannot connect to http://u:p@ss/synthetic-proxy-pass@proxy.example:3128 now").contains("synthetic-proxy-pass"))
        #expect(Secrets.scrub("model not found (404), retry later") == "model not found (404), retry later")
    }
    @Test func aBlindClickDoesNotNag() {
        for t in ["send an email to Ana saying hi", "reply to the last message", "log in to my account", "open the second result"] { #expect(click(t) == .allow, "\(t)") }
        #expect(click("don't send it, delete it") == .confirm(Gate.unnamed) && click("delete the draft and send the other one") == .confirm(Gate.unnamed))
        #expect(verdict(.key("cmd+Return", times: 1), .init(bundleID: notes), "post this comment") == .allow)
    }
    @Test func aLoneModifierCanBeHeld() throws {
        #expect(try Keys.held("shift") == KeyCombo(flags: .maskShift, named: 56, character: nil))
        #expect(try Keys.held("w").character == "w")
    }
    // test_voice_e2e: stop words
    @Test func stopWordsInEveryLanguage() {
        for s in ["Stop.", "STOP!", "Stop, stop.", "please stop", "Slipstream, stop.", "stop it", "Cancel.", "never mind", "Arr\u{EA}te.", "arr\u{EA}te !", "Arr\u{EA}tez.", "arr\u{EA}te-toi", "annule", "para", "Stopp!", "pare",
                  "وقف.", "توقف", "توقّف", "قف!", "كفى", "停止。", "やめて", "멈춰", "Стоп!", "रुको"] { #expect(Talk.meansStop(s), "\(s)") }
        for s in ["stop the timer", "open the stopwatch", "type stop", "cancel my subscription", "para el correo", "arr\u{EA}te la musique", "توقف عن التشغيل الآن واغلق النافذة", "[BLANK_AUDIO]", "", "Open the notes fixture"] { #expect(!Talk.meansStop(s), "\(s)") }
    }
}

// These share the last scroll with FreefallTests, so they run in turn with it.
extension FreefallTests {
    // test_instant: grammar cases not ported yet
    @Test func instantGrammar() {
        Instant.lastScroll = nil
        #expect(Instant.parse("zoom in") == .key("cmd+=", times: 1) && Instant.parse("zoom out") == .key("cmd+-", times: 1) && Instant.parse("press return") == .key("return", times: 1))
        #expect(Instant.parse("Scroll up 5") == .scroll(.up, amount: 5, at: nil, modifiers: []))
        for (said, app) in [("open Safari", "safari"), ("open System Settings", "system settings"), ("open ~/Projects", "~/projects")] {
            guard case .openApp(let n)? = Instant.parse(said) else { Issue.record("\(said) is not an open"); continue }
            #expect(n.lowercased() == app, "\(said)")
        }
        for s in ["find the cheapest flight to Lisbon", "open settings and turn on dark mode", "open the file in Preview", "press the blue button", "scroll down and click buy", "scroll down 500",
                  "click the Send button", "again", "a little more", "", "   ", "type", "open"] { #expect(Instant.parse(s) == nil, "\(s)") }
    }
    @Test func againAndAnotherFollowTheLastScroll() {
        defer { Instant.lastScroll = nil; Instant.clock = { ProcessInfo.processInfo.systemUptime } }
        Instant.lastScroll = (0, .up, 1); Instant.clock = { 1 }
        #expect(Instant.parse("a bit more") == .scroll(.up, amount: 1, at: nil, modifiers: []))
        Instant.lastScroll = (100, .down, 7); Instant.clock = { 101 }
        #expect(Instant.parse("another one") == .scroll(.down, amount: 7, at: nil, modifiers: []))
        #expect(Instant.parse("scroll up 2 pages") == .scroll(.up, amount: 2 * Instant.page, at: nil, modifiers: []))
    }
}
