import Foundation

// The idea of a pointer tolerance, and the test shapes for it, come from Freefall (MIT License, Copyright (c) 2026 Freefall contributors):
// PointerTolerance and InputArbiter in app/Sources/FreefallCore/Safety.swift. See THIRD_PARTY.md.

/// How much mouse or scroll movement counts as "you took over". Clicks, keys and Esc always do.
public enum Tolerance: String, CaseIterable, Sendable {
    /// What the app always did: more than 160 points of pointer travel.
    case normal
    /// For shaky hands, gamepads and head pointers that drift by themselves.
    case relaxed
    public static let standard = Tolerance.normal
    public init(stored: String?) { self = stored.flatMap(Tolerance.init(rawValue:)) ?? .normal }
    public var title: String { self == .normal ? "Normal" : "Relaxed" }
    public var note: String {
        self == .normal ? "Moving the mouse a good way, scrolling, clicking or pressing a key stops Slipstream."
            : "Needs bigger movements before the mouse or scrolling stops Slipstream. Clicks, keys and Esc still stop it at once."
    }
    public var moveTravel: Double { self == .normal ? 160 : 400 }
    public var scrollTravel: Double { self == .normal ? 30 : 120 }
}

/// Adds up pointer or wheel travel that keeps going. A pause longer than 0.4 s starts the count again, so a bumped desk never counts.
public struct Takeover: Sendable {
    public var tolerance: Tolerance
    public static let pause = 0.4
    private var moved = 0.0, movedAt = 0.0, rolled = 0.0, rolledAt = 0.0, netX = 0.0, netY = 0.0
    public init(_ t: Tolerance = .normal) { tolerance = t }

    /// Pointer movement of `dx`, `dy` points at time `at`. True once it adds up to a takeover.
    public mutating func moves(dx: Double, dy: Double, at: Double) -> Bool {
        // The first move after a pause only starts the count, exactly as before there was a setting.
        if at - movedAt > Self.pause { moved = 0; netX = 0; netY = 0 } else { moved += hypot(dx, dy); netX += dx; netY += dy }
        movedAt = at
        // A shaking hand travels far but goes nowhere: relaxed counts only how far the pointer actually got.
        return tolerance == .relaxed ? hypot(netX, netY) > tolerance.moveTravel : moved > tolerance.moveTravel
    }
    /// Wheel or trackpad scrolling. `lines` is true for a mouse wheel, whose steps are counted in lines (about 10 points each).
    public mutating func scrolls(dx: Double, dy: Double, lines: Bool, at: Double) -> Bool {
        rolled = at - rolledAt > Self.pause ? 0 : rolled
        rolled += hypot(dx, dy) * (lines ? 10 : 1); rolledAt = at
        return rolled > tolerance.scrollTravel
    }
    public mutating func reset() { moved = 0; rolled = 0; netX = 0; netY = 0 }
}

/// What the menu bar icon shows.
public enum Activity: Equatable, Sendable {
    case idle, listening, working
    public init(listening: Bool, working: Bool) { self = working ? .working : listening ? .listening : .idle }
    public var symbol: String { self == .idle ? "cursorarrow.motionlines" : self == .listening ? "mic.fill" : "cursorarrow.rays" }
    public var label: String { self == .idle ? "Slipstream" : self == .listening ? "Slipstream, listening" : "Slipstream, working" }
}

/// A second copy of the app is refused; the first one comes to the front. A restart starts the new copy while the old one is still closing.
public enum SingleInstance {
    public enum Verdict: Equatable, Sendable {
        case go
        /// Another copy of this one is closing: wait for it, then carry on.
        case waitThenGo(Int32)
        /// Another copy is already running: bring it to the front and quit.
        case stand(activate: Int32)
    }
    public static let restartFlag = "--restarted-from"
    public static func restartedFrom(_ args: [String]) -> Int32? {
        guard let i = args.firstIndex(of: restartFlag), args.indices.contains(i + 1) else { return nil }
        return Int32(args[i + 1])
    }
    public static func decide(me: Int32, running: [Int32], restartedFrom old: Int32?) -> Verdict {
        let others = Array(Set(running.filter { $0 != me })).sorted()
        guard let first = others.first else { return .go }
        if let old, others == [old] { return .waitThenGo(old) }
        return .stand(activate: others.first { $0 != old } ?? first)
    }
}

/// A log that grows without end fills the disk: past the limit it becomes the one old file.
public enum LogRotation {
    public static let limit = 5 * 1024 * 1024
    public static func old(_ url: URL) -> URL { url.appendingPathExtension("old") }
    @discardableResult
    public static func rotateIfNeeded(_ url: URL, limit: Int = limit) -> Bool {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size >= limit else { return false }
        try? fm.removeItem(at: old(url))
        return (try? fm.moveItem(at: url, to: old(url))) != nil
    }
}
