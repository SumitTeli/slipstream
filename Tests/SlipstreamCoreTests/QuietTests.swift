import Testing
@testable import SlipstreamCore

@Suite struct QuietTests {
    /// Speech for 3 s, then only the room for 3 s. Levels arrive every 12 ms, as from a microphone.
    func pause(room: ClosedRange<Double>, voice: ClosedRange<Double>) -> (during: Double, after: Double) {
        var q = Quiet(now: 0), g = SystemRandomNumberGenerator(), during = 0.0
        for i in 0..<500 {
            let t = Double(i) * 0.012, talking = t < 3
            // Voices have gaps between syllables.
            q.heard(Double.random(in: talking && i % 12 < 8 ? voice : room, using: &g), at: t)
            if talking, i % 40 == 0 { q.words(at: t) }
            if t > 1, talking { during = max(during, q.length(at: t)) }
        }
        return (during, q.length(at: 6))
    }
    @Test func worksInQuietAndNoisyRooms() {
        for (name, room, voice) in [("quiet", 0.05...0.15, 0.5...0.8), ("fan", 0.35...0.50, 0.6...0.9), ("loud laptop mic", 0.20...0.75, 0.6...1.0), ("music on", 0.5...1.0, 0.6...1.0)] {
            let p = pause(room: room, voice: voice)
            #expect(p.during < 0.6, "\(name): cut someone off")
            #expect(p.after > 1.5, "\(name): never noticed the pause, \(p.after)")
        }
    }
}
