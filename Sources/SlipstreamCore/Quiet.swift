import Foundation

/// Tells when someone has stopped talking, in a silent room or a noisy one.
public struct Quiet: Sendable {
    private var levels: [(t: Double, v: Double)] = []
    private var lastLoud: Double
    private var lastWords: Double
    public init(now: Double) { lastLoud = now; lastWords = now }

    public mutating func heard(_ level: Double, at t: Double) {
        levels.append((t, level))
        levels.removeAll { t - $0.t > 4 }
        let s = levels.map(\.v).sorted()
        // The room is what is there most of the quiet time; a voice stands well clear of it.
        let floor = s[s.count / 4], top = s[min(s.count - 1, s.count * 19 / 20)]
        if level > floor + max(0.10, (top - floor) * 0.5) { lastLoud = t }
    }
    public mutating func words(at t: Double) { lastWords = t }
    /// How long there has been no voice, by sound alone.
    public func sound(at t: Double) -> Double { t - lastLoud }
    private var caught = -1.0
    /// The recogniser was given all that was said and has had time to write it down.
    public mutating func caughtUp(at t: Double) { caught = t }
    /// Silence in both sound and words. If the room never goes quiet, no new words for a while is enough.
    public func length(at t: Double) -> Double {
        // Then there are no words on their way any more, and silence is silence.
        if caught > lastLoud, t >= caught { return t - lastLoud }
        let words = t - lastWords
        return max(min(words, t - lastLoud), words - 0.8)
    }
}
