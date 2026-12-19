import Testing
@testable import SlipstreamCore

@Suite struct TalkTests {
    func next(_ t: inout Talk, _ s: String, _ q: Double = 0) -> String? { t.ready(s, quiet: q, frontApp: "com.apple.finder", page: nil) }
    @Test func runsFinishedPartsMidSentence() {
        var t = Talk()
        #expect(next(&t, "Close Brave") == nil)
        #expect(next(&t, "Close Brave and") == nil)
        #expect(next(&t, "Close Brave and open") == "Close Brave")
        #expect(next(&t, "Close Brave and open YouTube and search") == nil)
        #expect(next(&t, "Close Brave and open YouTube and search Sidhu Moose Wala") == nil)
        #expect(t.finish("Close Brave and open YouTube and search Sidhu Moose Wala.", frontApp: nil, page: nil) == ["open YouTube and search Sidhu Moose Wala"])
    }
    @Test func runsOnAShortPauseButNeverTwice() {
        var t = Talk()
        #expect(next(&t, "scroll down", 0.2) == nil)
        #expect(next(&t, "scroll down", 0.5) == "scroll down")
        #expect(next(&t, "scroll down", 2) == nil)
        #expect(t.finish("scroll down", frontApp: nil, page: nil) == [])
    }
    @Test func waitsWhenMoreIsComing() {
        var t = Talk()
        #expect(next(&t, "search for lofi on YouTube", 0.5) == nil)
        #expect(next(&t, "reply to the email from", 3) == nil)
        #expect(next(&t, "reply to the email from Sam", 0.5) == nil)
        #expect(next(&t, "reply to the email from Sam", 1.2) == "reply to the email from Sam")
        #expect(t.finish("reply to the email from Sam and say thanks", frontApp: nil, page: nil) == ["say thanks"])
    }
    @Test func openMicrophoneKeepsOnlyNewWords() {
        var t = Talk()
        _ = t.finish("scroll down", frontApp: nil, page: nil)
        #expect(t.fresh("scroll down and then up") == "and then up")
        t.skip("scroll down and then up")
        #expect(t.fresh("scroll down and then up") == "")
        #expect(Talk.endsListening("Stop listening.") && !Talk.endsListening("stop listening to music"))
    }
    @Test func leavesPlainWordsTogether() {
        var t = Talk()
        #expect(t.finish("find salt and pepper recipes", frontApp: nil, page: nil) == ["find salt and pepper recipes"])
        #expect(Talk.meansStop("Stop.") && Talk.meansStop("cancel that") && !Talk.meansStop("stop the music in Spotify please"))
    }

    // Heard in a live test: "Open Notes, oh wait" ran Notes before the correction came.
    @Test func aCorrectionHoldsWhatCameBefore() {
        var t = Talk()
        #expect(t.ready("Open Notes, oh wait", quiet: 2, frontApp: nil, page: nil) == nil)
        #expect(t.ready("Open Notes, no wait", quiet: 2, frontApp: nil, page: nil) == nil)
        var u = Talk()
        #expect(u.finish("Open Notes, oh wait, open Calculator", frontApp: nil, page: nil) == ["Open Notes, oh wait, open Calculator"])
        var v = Talk()
        #expect(v.ready("open Calculator", quiet: 0.7, frontApp: nil, page: nil) == "open Calculator")
        #expect(Talk.correcting("open notes, i mean calculator") && Talk.correcting("wait no") && !Talk.correcting("wait for the page to load") && !Talk.correcting("no more ads"))
    }
    @Test func ordersAreNotRoomTalk() {
        for t in ["Open Scribble and join the game", "okay now play lofi on youtube", "Can you search for flights", "go to my inbox", "Slipstream, mute", "Right now, what's on my screen?", "what is this", "which tab has my email",
                  "Now, uh, refresh the scribble and join new game", "reload the page", "disconnect the VPN", "pick the second one", "the race is over so start again and win"] {
            #expect(Talk.soundsLikeCommand(t), "\(t)")
        }
        for t in ["I think we should leave", "did you see that", "the open window is cold", "go home Tom", "", "what time is dinner", "how was your day", "we went there and then came back", "I'll call you and then we eat"] {
            #expect(!Talk.soundsLikeCommand(t), "\(t)")
        }
    }
}
