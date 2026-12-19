import CoreGraphics
import Foundation

/// A standing instruction that outlives the request that made it.
public enum Rule: Equatable, Sendable {
    /// Local and free: when this text or control appears in front, press it or say something.
    case appears(String, say: String?)
    /// Needs judgment: a model looks whenever the screen has changed.
    case judge(String)
    /// Local and fast: click whatever has this colour each time it turns up somewhere new.
    case chase(hex: String)

    public var summary: String {
        switch self {
        case .appears(let t, let say): return say == nil ? "Pressing \"\(t)\" when it appears" : "Waiting for \"\(t)\""
        case .judge(let s): return "Watching: \(s)"
        case .chase: return "Clicking each target"
        }
    }
}

/// Remembers what was there last time, so a rule fires once per appearance and not on every look.
public struct Edge: Sendable {
    private var there = false
    public init() {}
    public mutating func rises(_ now: Bool) -> Bool { defer { there = now }; return now && !there }
}

/// Keeps one real event from being handled twice, and lets a second one count even if it looks the same.
public struct Moment: Sendable {
    public private(set) var earlier: [String] = []
    private var done = false, doneAt = 0.0
    private var tried: Set<String> = [], triedSince = 0.0
    /// However settled a moment looks, it is looked at again after this long: a game or a feed never goes blank in between.
    public static let recheck = 6.0
    public init() {}
    public var isDone: Bool { done }
    /// The last careful look said this goes on: the next one needs no glance first.
    public private(set) var ongoing = false
    public mutating func over() { done = false; tried = []; ongoing = false }
    /// A careful check costs time, so each view gets one, and a moment at most three every few seconds.
    public mutating func worthChecking(_ view: String, at t: Double = 0) -> Bool {
        if done, t - doneAt >= Self.recheck { done = false; tried = [] }
        if t - triedSince >= Self.recheck { tried = []; triedSince = t }
        return !done && tried.count < 3 && tried.insert(view).inserted
    }
    public mutating func dealtWith(_ what: String, at t: Double = 0) { done = true; ongoing = false; doneAt = t; earlier = (earlier + [what]).suffix(4) }
    /// Something that goes on, like guessing until right: remembered, but the next look may act again.
    public mutating func goesOn(_ what: String?) { done = false; tried = []; ongoing = true; if let what { earlier = (earlier + [what]).suffix(6) } }
}

public enum Target {
    /// Whole words only, so waiting for "OK" never presses "Book now".
    public static func names(_ label: String, _ want: String) -> Bool {
        func words(_ s: String) -> String { " " + s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") + " " }
        let w = words(want)
        return w.count > 2 ? words(label).contains(w) : label.lowercased().contains(want.lowercased())
    }
    public static func close(_ a: (r: Int, g: Int, b: Int), _ b: (r: Int, g: Int, b: Int), within d: Int = 24) -> Bool {
        abs(a.r - b.r) < d && abs(a.g - b.g) < d && abs(a.b - b.b) < d
    }
    /// Centre of the densest patch of a colour in a 32-bit BGRA picture, or nil. Looks at every `step`th pixel.
    public static func find(_ base: UnsafePointer<UInt8>, width: Int, height: Int, rowBytes: Int, r: Int, g: Int, b: Int, tolerance: Int = 36, step: Int = 3, minimum: Int = 8) -> CGPoint? {
        let cell = 24, cols = width / cell + 1, rows = height / cell + 1
        var count = [Int](repeating: 0, count: cols * rows), sx = count, sy = count
        var y = 0
        while y < height {
            let row = base + y * rowBytes
            var x = 0
            while x < width {
                let p = row + x * 4
                if abs(Int(p[0]) - b) < tolerance, abs(Int(p[1]) - g) < tolerance, abs(Int(p[2]) - r) < tolerance {
                    let i = (y / cell) * cols + x / cell
                    count[i] += 1; sx[i] += x; sy[i] += y
                }
                x += step
            }
            y += step
        }
        guard let best = count.indices.max(by: { count[$0] < count[$1] }), count[best] >= minimum else { return nil }
        // Take in the neighbours, since a target usually straddles cells.
        var n = 0, tx = 0, ty = 0
        let cx = best % cols, cy = best / cols
        for dy in -1...1 { for dx in -1...1 where (0..<cols).contains(cx + dx) && (0..<rows).contains(cy + dy) {
            let i = (cy + dy) * cols + cx + dx
            n += count[i]; tx += sx[i]; ty += sy[i]
        } }
        return CGPoint(x: Double(tx) / Double(n), y: Double(ty) / Double(n))
    }
}
