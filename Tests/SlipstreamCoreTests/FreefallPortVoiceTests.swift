import Testing
@testable import SlipstreamCore

/// Freefall's spoken stop cases (tests/test_voice_e2e.py), plus spoken Hindi in Latin letters as Apple's speech writes it for Indian English.
@Suite struct FreefallPortVoiceTests {
    // Freefall: test_voice_e2e.py::test_stop_words
    @Test(arguments: ["Stop.", "stop", "STOP!", "Stop, stop.", "please stop", "Slipstream, stop.", "stop it", "Cancel.", "never mind", "Arrête.", "arrête !",
                      "Arrêtez.", "arrête-toi", "annule", "para", "Stopp!", "pare", "وقف.", "توقف", "توقّف", "قف!", "كفى", "停止。", "やめて", "멈춰", "Стоп!", "रुको",
                      "Ruko.", "ruk jao", "band karo", "bas", "Bas bas."])
    func stops(_ text: String) { #expect(Talk.meansStop(text), "\(text)") }
    // Freefall: test_voice_e2e.py::test_not_stop_words
    @Test(arguments: ["stop the timer", "open the stopwatch", "type stop", "cancel my subscription", "para el correo", "arrête la musique",
                      "توقف عن التشغيل الآن واغلق النافذة", "", "Open the notes fixture", "bas ki timing check karo", "band karo the window"])
    func doesNotStop(_ text: String) { #expect(!Talk.meansStop(text), "\(text)") }
}

@Suite struct FreefallPortMicWatchTests {
    // Freefall: ListeningAudioWatchTests.swift::watchWarnsOnceAfterNoAudioAndRecoversWhenAudioReturns
    @Test func warnsOnceThenClearsWhenSoundReturns() {
        var w = MicWatch(timeout: 2)
        w.start(now: 10)
        let early = w.check(now: 11.9); #expect(!early)
        let first = w.check(now: 12); #expect(first)
        let again = w.check(now: 15); #expect(!again)
        let back = w.sound(now: 16); #expect(back)
        let normal = w.sound(now: 16.1); #expect(!normal)
        let soon = w.check(now: 17.9); #expect(!soon)
        let next = w.check(now: 18.1); #expect(next)
    }
    // Freefall: ListeningAudioWatchTests.swift::watchIgnoresAudioAfterStopAndTracksQuietPCMAsAudio
    @Test func ignoresSoundAfterStop() {
        var w = MicWatch(timeout: 2)
        w.start(now: 0)
        let quiet = w.sound(now: 1); #expect(!quiet)
        let tick = w.check(now: 2.9); #expect(!tick)
        let stalled = w.check(now: 3); #expect(stalled)
        w.stop()
        let stopped = w.check(now: 10); #expect(!stopped)
        let late = w.sound(now: 10.1); #expect(!late)
        w.start(now: 20)
        let fresh = w.check(now: 21.9); #expect(!fresh)
        let stalledAgain = w.check(now: 22); #expect(stalledAgain)
    }
}
