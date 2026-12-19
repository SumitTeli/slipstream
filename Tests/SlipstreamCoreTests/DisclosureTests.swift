import Foundation
import Testing
@testable import SlipstreamCore

// The wording rules follow Freefall's DisclosureTests (MIT License, Copyright (c) 2026 Freefall contributors): say what is sent, to whom, and what stays on the Mac. See THIRD_PARTY.md.
@Suite struct DisclosureTests {
    @Test func namesTheCompanyThatWasChosen() {
        let t = Disclosure.fullText(to: "Groq")
        #expect(t.contains("You chose Groq") && t.contains("Sent to Groq") && !t.contains("Anthropic") && !t.contains("Claude"))
    }
    @Test func saysWhatLeavesToWhomAndThatVoiceStays() {
        let t = Disclosure.fullText()
        for word in ["Anthropic", "Words", "Screen text", "Pictures", "Your voice"] { #expect(t.contains(word)) }
        let voice = Disclosure.items().first { $0.heading == "Your voice" }!
        #expect(voice.body.contains("Stays on this Mac") && !voice.body.contains("Anthropic"))
        for i in Disclosure.items().dropLast() { #expect(i.body.contains("Anthropic")) }
        #expect(Disclosure.fullText().contains("Nothing is sent until you agree"))
    }
    @Test func everyoneItHearsIsMentionedForAlwaysListening() {
        #expect(Disclosure.items().first!.body.contains("always listening") && Disclosure.items().first!.body.contains("other people"))
    }
    @Test func screenTextLineFollowsTheSetting() {
        #expect(Disclosure.items(pageText: true)[1].body.contains("text in the window in front"))
        #expect(Disclosure.items(pageText: false)[1].body.contains("stays here"))
    }
    @Test func plainWordsNoJargon() {
        let t = Disclosure.fullText().lowercased()
        for jargon in ["api", "token", "payload", "telemetry", "llm"] { #expect(!t.contains(jargon)) }
    }
    @Test func someoneWhoNeverAgreedMustSeeIt_includingExistingUsers() {
        #expect(Disclosure.needed(accepted: nil) && Disclosure.needed(accepted: 0) && !Disclosure.needed(accepted: Disclosure.version) && !Disclosure.needed(accepted: Disclosure.version + 1))
        #expect(Disclosure.showAtLaunch(accepted: nil, hasKey: true, usedBefore: false))   // a saved key
        #expect(Disclosure.showAtLaunch(accepted: nil, hasKey: false, usedBefore: true))   // used the app before
        #expect(!Disclosure.showAtLaunch(accepted: nil, hasKey: false, usedBefore: false)) // brand new: shown when the key is saved
        #expect(!Disclosure.showAtLaunch(accepted: Disclosure.version, hasKey: true, usedBefore: true))
    }
    @Test func nothingIsSentUntilAccepted_andAcceptingIsKept() async throws {
        var saved: Int?
        let c = Consent(accepted: nil, save: { saved = $0 })
        #expect(c.state == .waiting && !c.isAccepted)
        let shown = Counter()
        Task { try? await Task.sleep(for: .milliseconds(60)); c.accept() }
        try await c.agreed(present: { shown.bump() }, poll: .milliseconds(10))
        #expect(c.isAccepted && saved == Disclosure.version && shown.value == 1)
        // Already agreed: no sheet, no wait.
        try await c.agreed(present: { shown.bump() }, poll: .milliseconds(10))
        #expect(shown.value == 1)
        #expect(Consent(accepted: Disclosure.version, save: { _ in }).isAccepted)
    }
    @Test func aRequestWaitingWhileTheSheetIsOpenIsNotLost() async throws {
        let c = Consent(accepted: nil, save: { _ in })
        let waiter = Task { try await c.agreed(present: {}, poll: .milliseconds(5)); return "went through" }
        try await Task.sleep(for: .milliseconds(50))
        c.accept()
        #expect(try await waiter.value == "went through")
    }
    @Test func notNowFailsPlainlyAndTheNextRequestAsksAgain() async throws {
        let c = Consent(accepted: nil, save: { _ in })
        Task { try? await Task.sleep(for: .milliseconds(30)); c.decline() }
        await #expect(throws: ConsentDeclined.self) { try await c.agreed(present: {}, poll: .milliseconds(5)) }
        #expect(c.state == .declined && !c.isAccepted && "\(ConsentDeclined())".contains("OK"))
        let shown = Counter()
        Task { try? await Task.sleep(for: .milliseconds(30)); c.accept() }
        try await c.agreed(present: { shown.bump() }, poll: .milliseconds(5))
        #expect(shown.value == 1 && c.isAccepted)
    }
    @Test func cancellingEndsTheWaitWithoutAnAgreement() async {
        let c = Consent(accepted: nil, save: { _ in })
        let t = Task { try await c.agreed(present: {}, poll: .milliseconds(5)) }
        try? await Task.sleep(for: .milliseconds(20)); t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
        #expect(!c.isAccepted)
    }
}
final class Counter: @unchecked Sendable { private let l = NSLock(); private var n = 0; func bump() { l.withLock { n += 1 } }; var value: Int { l.withLock { n } } }
