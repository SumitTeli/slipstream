import CoreGraphics
import Foundation

// The window check and the repeat rule follow Freefall (MIT License, Copyright (c) 2026 Freefall contributors).

/// Windows front to back at one moment, to notice when something slid in between looking and clicking.
public struct WindowStack: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public var id: Int, owner: Int32, frame: CGRect
        public init(id: Int, owner: Int32, frame: CGRect) { self.id = id; self.owner = owner; self.frame = frame }
    }
    public var items: [Item]
    public init(_ items: [Item]) { self.items = items }
    /// Rows as macOS gives them. Invisible windows and our own, which let clicks through, do not count.
    public init(rows: [[String: Any]], own: Int32) {
        items = rows.compactMap { w in
            guard let b = w["kCGWindowBounds"] as? [String: CGFloat], let id = (w["kCGWindowNumber"] as? NSNumber)?.intValue, let owner = (w["kCGWindowOwnerPID"] as? NSNumber)?.int32Value, owner != own else { return nil }
            if let a = (w["kCGWindowAlpha"] as? NSNumber)?.doubleValue, a <= 0 { return nil }
            return Item(id: id, owner: owner, frame: CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0))
        }
    }
    public func top(at p: CGPoint) -> Item? { items.first { $0.frame.contains(p) } }
    /// A window that was not there when the picture was taken would catch this click.
    public func covered(_ p: CGPoint, since before: WindowStack) -> Bool {
        guard let now = top(at: p) else { return false }
        return now != before.top(at: p) && !before.items.contains { $0.id == now.id }
    }
}

/// The same actions on a screen that does not react: say so once, then stop.
public struct Repeats: Sendable {
    public enum Verdict: Equatable, Sendable { case fine, warn, stuck }
    private var last = "", streak = 0
    public init() {}
    public mutating func after(_ actions: String, changed: Bool) -> Verdict {
        // A turn that only looked or waited neither repeats nor resets.
        guard !actions.isEmpty else { return .fine }
        streak = actions == last && !changed ? streak + 1 : 0
        last = actions
        return streak == 0 ? .fine : streak == 1 ? .warn : .stuck
    }
}
