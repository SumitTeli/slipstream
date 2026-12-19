import CoreGraphics
import Foundation
import Testing
@testable import SlipstreamCore

// Test data from Freefall's test suite (test_instant.py, test_risk_word_forms.py, test_gate_*.py, test_redact.py, ClientTests).
// MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.
@Suite(.serialized) struct FreefallTests {
    private func scroll(_ d: ScrollDirection, _ n: Int) -> Action { .scroll(d, amount: n, at: nil, modifiers: []) }

    @Test func scrollsTheWayPeopleSayIt() {
        Instant.lastScroll = nil
        let p = Instant.page
        for (said, want) in [("scroll up 5", scroll(.up, 5)), ("scroll down by 2 notches", scroll(.down, 2)), ("scroll down a bit", scroll(.down, 2)), ("scroll up a lot", scroll(.up, 20)), ("please scroll down.", scroll(.down, 8)),
                             ("Scroll down a full page", scroll(.down, p)), ("scroll up one whole screen", scroll(.up, p)), ("scroll down 2 pages", scroll(.down, 2 * p)), ("scroll down three pages", scroll(.down, 3 * p)), ("scroll up half a page", scroll(.up, p / 2)),
                             ("page down", scroll(.down, p)), ("Page up.", scroll(.up, p)), ("Another page, please", scroll(.down, p)), ("one more page", scroll(.down, p))] { #expect(Instant.parse(said) == want, "\(said)") }
        for s in ["another", "another one", "scroll down 40 pages", "scroll down a page and click the link", "go to the next page of results", "another tab", "again", "a little more"] { #expect(Instant.parse(s) == nil, "\(s)") }
    }
    @Test func againMeansTheLastScrollForAWhile() {
        defer { Instant.lastScroll = nil; Instant.clock = { ProcessInfo.processInfo.systemUptime } }
        Instant.lastScroll = (100, .down, 8)
        Instant.clock = { 114.9 }; #expect(Instant.parse("again") == scroll(.down, 8))
        Instant.clock = { 101 }; #expect(Instant.parse("a little more") == scroll(.down, 4))
        Instant.clock = { 115.1 }; #expect(Instant.parse("again") == nil)
        Instant.lastScroll = (100, .up, 3); Instant.clock = { 105 }
        #expect(Instant.parse("keep going") == scroll(.up, 3) && Instant.parse("Another page, please") == scroll(.up, 3))
        Instant.clock = { 130 }; #expect(Instant.parse("Another page, please") == scroll(.down, Instant.page))
    }
    @Test func pressesAndClicks() {
        #expect(Instant.parse("next tab") == .key("ctrl+Tab", times: 1) && Instant.parse("go to the previous tab") == .key("ctrl+shift+Tab", times: 1))
        #expect(Instant.parse("press cmd+t") == .key("cmd+t", times: 1) && Instant.parse("press command shift t") == .key("command+shift+t", times: 1) && Instant.parse("press Enter") == .key("enter", times: 1) && Instant.parse("press cmd + l") == .key("cmd+l", times: 1))
        #expect(Instant.parse("click") == .click(.left, count: 1, at: nil, modifiers: []) && Instant.parse("double click") == .click(.left, count: 2, at: nil, modifiers: []) && Instant.parse("right-click here") == .click(.right, count: 1, at: nil, modifiers: []))
        #expect(Instant.parse("press the blue button") == nil && Instant.parse("press send") == nil && Instant.parse("press a") == nil)
    }
    @Test func typesOnlyPlainDictation() {
        #expect(Quick.parse(#"type "see you at 5, ok""#, frontApp: nil) == .actions([.type("see you at 5, ok")]) && Quick.parse("type hello world", frontApp: nil) == .actions([.type("hello world")]))
        #expect(Quick.parse("type a reply to Anna", frontApp: nil) == nil && Quick.parse("type thanks, see you then", frontApp: nil) == nil)
    }
    @Test func knowsKeysByEveryName() throws {
        #expect(try Keys.parse("ctrl+alt+del") == KeyCombo(flags: [.maskControl, .maskAlternate], named: 117, character: nil))
        #expect(try Keys.parse("delete").named == 51 && Keys.parse("arrowleft").named == 123 && Keys.parse("pgdn").named == 121 && Keys.parse("spacebar").named == 49)
        #expect(throws: (any Error).self) { try Keys.parse("cmd+nope") }
    }
    @Test func stopsForEveryWayOfSayingStop() {
        for s in ["stop", "stop it", "stop now", "stop that", "stop, stop", "Cancel.", "cancel that", "cancel it", "abort", "halt", "never mind", "nevermind", "freeze", "hey stop", "ok stop please"] { #expect(Talk.meansStop(s), "\(s)") }
        for s in ["stop the timer", "open the stopwatch", "type stop", "cancel my subscription", "", "Open the notes fixture"] { #expect(!Talk.meansStop(s), "\(s)") }
    }
    @Test func asksBeforeRiskyButtons() {
        for s in ["Deleting\u{2026}", "Send messages", "Pay invoices", "Remove members", "Change passwords", "Sign In", "Purchases", "sending the report", "sends", "submission", "replying", "forwarding the email", "publishing", "posting to the feed", "tweeting", "deletion", "removal", "erasure", "trashing", "emptying the trash", "uninstalling", "paying the invoice", "payments", "buys", "placing an order", "transferring money", "wires", "passcodes", "credentials", "unsubscribing", "logging in", "logins", "cancelling my subscription", "cancels the membership", "Unsubscribe", "Sign In with Google", "Login", "Cancel subscription", "Resend code", "Passphrase", "API key", "Private keys", "Place the orders", "placing your order", "Order now",
                  "حذف", "إرسال", "دفع", "شراء", "تسجيل الدخول", "हटाएं", "भेजें", "भुगतान करें", "सबमिट करें", "删除", "发送", "提交", "登录", "削除", "送信", "ログイン", "삭제", "보내기", "제출", "로그인", "Удалить", "Отправить", "Войти", "Supprimer", "Envoyer", "Se connecter", "Eliminar", "Enviar", "Iniciar sesión", "Löschen", "Senden", "Anmelden",
                  "Ｓｅｎｄ", "𝐒𝐞𝐧𝐝", "Ѕеnd", "Dеlеtе", "Pаy", "Eliminacio\u{301}n", "De\u{200B}lete", "Se\u{AD}nd", "SUBM\u{130}T"] { #expect(Risk.risky(s), "\(s)") }
        for s in ["Orders", "Your Orders", "Recent orders", "Order history", "Order", "Deleted Items", "Paid", "Posted", "postcard", "Postpone", "Postal code", "payload", "deleterious", "spending", "Sender", "Formatting", "Format", "wired", "Design inbox", "Catalog index", "Erasmus", "Buyer", "Removable", "Repayment", "Transference", "Cancel", "Search", "Next"] { #expect(!Risk.risky(s), "\(s)") }
    }
    @Test func readsTheDialogAroundAButton() {
        let d = "Delete \u{201C}Report 12\u{201D}? This cannot be undone."
        func ask(_ a: Action, _ c: GateContext, _ r: String = "") -> Bool { if case .confirm = Gate.check(a, c, request: r) { return true }; return false }
        #expect(ask(.pressElement(5), .init(label: "OK", dialog: d)) && !ask(.pressElement(6), .init(label: "Cancel", dialog: d)) && ask(.key("Return", times: 1), .init(label: "OK", dialog: d)) && !ask(.pressElement(5), .init(label: "OK", dialog: "Saved.")))
        for s in ["Keep it", "Don\u{2019}t delete", "No", "Close", "Never mind"] { #expect(Risk.backsOut(s), "\(s)") }
        // Asked to log in, the Log in button is what was asked for. Deleting still asks.
        #expect(!ask(.pressElement(1), .init(label: "Log in"), "log in with my name") && ask(.pressElement(1), .init(label: "Log in"), "open the page") && ask(.pressElement(1), .init(label: "Delete"), "delete it"))
    }
    @Test func asksBeforeSendingFromABrowser() {
        func ask(_ k: String, _ host: String, _ r: String) -> Bool { if case .confirm = Gate.check(.key(k, times: 1), .init(bundleID: "com.google.chrome", host: host), request: r) { return true }; return false }
        #expect(ask("cmd+Return", "mail.google.com", "write hi to sam") && !ask("cmd+Return", "mail.google.com", "send it") && !ask("Return", "mail.google.com", "the receiver") && !ask("Return", "mail.google.com", "do not send, just add it") && ask("Return", "web.whatsapp.com", "type hi") && !ask("Return", "web.whatsapp.com", "send hi to sam") && !ask("Return", "www.google.com", "search for jev"))
    }
    @Test func keepsSecretsOut() {
        #expect(Secrets.mentions("log in with my password hunter2") && !Secrets.mentions("my channel is cooking"))
        #expect(Secrets.scrub("paste sk-proj-AbC123dEf456GhI789jKl0 into the field") == "paste into the field" && Secrets.scrub("open my channel on youtube") == "open my channel on youtube")
        for s in ["Enter your password", "Please type the verification code we sent", "Confirm your Apple ID passcode here", "What is your PIN?", "Re-enter password", "Paste the 2FA code"] { #expect(Risk.asksForSecret(s), "\(s)") }
        for s in ["Password", "Open Settings > Passwords to see saved logins", "Password field", "The code is in the README"] { #expect(!Risk.asksForSecret(s), "\(s)") }
    }
}
