import CoreGraphics
import Foundation

/// One thing to point out on screen, in global points.
public struct Mark: Equatable, Sendable, Identifiable {
    public let id: Int
    public let box: CGRect
    public let label: String
    public init(id: Int, box: CGRect, label: String) { self.id = id; self.box = box; self.label = label }
}

/// A plain stroke the model can combine into any picture. Points are screenshot pixels until converted.
public struct Sketch: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable { case line, arrow, circle, box, path }
    public let id: String
    public let kind: Kind
    public var points: [CGPoint]
    /// Circle only.
    public var radius: CGFloat = 0

    /// line and arrow: x1 y1 x2 y2. circle: x y radius. box: x y width height. path: x y x y ...
    public init(name: String, kind: String, numbers n: [Double]) throws {
        guard let k = Kind(rawValue: kind) else { throw ActionError("shape must be line, arrow, circle, box or path") }
        guard n.allSatisfy({ $0.isFinite && abs($0) < 100_000 }) else { throw ActionError("bad number in drawing") }
        func p(_ i: Int) -> CGPoint { CGPoint(x: n[i], y: n[i + 1]) }
        switch k {
        case .line, .arrow:
            guard n.count == 4 else { throw ActionError("\(kind) needs 4 numbers") }
            points = [p(0), p(2)]
            guard points[0] != points[1] else { throw ActionError("\(kind) needs two different ends") }
        case .circle:
            guard n.count == 3, n[2] > 0 else { throw ActionError("circle needs x, y and radius") }
            points = [p(0)]; radius = n[2]
        case .box:
            guard n.count == 4, n[2] > 0, n[3] > 0 else { throw ActionError("box needs x, y, width and height") }
            points = [p(0), CGPoint(x: n[0] + n[2], y: n[1] + n[3])]
        case .path:
            guard n.count >= 4, n.count % 2 == 0, n.count <= 240 else { throw ActionError("path needs 2 to 120 points") }
            let all = stride(from: 0, to: n.count, by: 2).map(p)
            points = all
            guard all.contains(where: { $0 != all[0] }) else { throw ActionError("path needs different points") }
        }
        id = name; self.kind = k
    }
    public func onScreen(_ m: ScreenMap) -> Sketch {
        var s = self
        let k = m.display.width / m.image.width
        s.points = points.map { CGPoint(x: m.display.minX + $0.x * k, y: m.display.minY + $0.y * k) }
        s.radius = radius * k
        return s
    }
}

public enum Picture {
    /// A drawing the model made up, as SVG. Only shapes and text get through: nothing that loads, links or runs.
    public static func clean(_ raw: String) throws -> String {
        guard let a = raw.range(of: "<svg", options: .caseInsensitive), let b = raw.range(of: "</svg>", options: [.caseInsensitive, .backwards]), a.lowerBound < b.lowerBound else { throw ActionError("the picture is not complete") }
        var s = String(raw[a.lowerBound..<b.upperBound])
        guard s.utf8.count <= 20_000 else { throw ActionError("the picture is too big") }
        let low = s.lowercased()
        let banned = ["<script", "<image", "<foreignobject", "<use", "<style", "<!doctype", "<!entity", "<?", "<iframe", "<a ", "<a>", "<animate", "<set", "href", "url(http", "url(//", "url(data", "url(file", "javascript:", "@import", " on"]
        if let b = banned.first(where: { $0 == " on" ? low.range(of: #"\son[a-z]+\s*="#, options: .regularExpression) != nil : low.contains($0) }) { throw ActionError("the picture uses \(b.trimmingCharacters(in: .whitespaces)), which is not allowed") }
        guard ["<path", "<circle", "<rect", "<ellipse", "<polygon", "<polyline", "<line ", "<text"].contains(where: low.contains) else { throw ActionError("the picture is empty") }
        guard low.contains("viewbox") else { throw ActionError("the picture needs a viewBox") }
        if !low.contains("xmlns=") { s = s.replacingOccurrences(of: "<svg", with: "<svg xmlns=\"http://www.w3.org/2000/svg\"", options: .caseInsensitive, range: s.startIndex..<s.index(s.startIndex, offsetBy: 4)) }
        return s
    }
}

public enum Ink {
    /// Places each label beside its box, inside the screen, never over another box or label.
    public static func place(_ boxes: [CGRect], sizes: [CGSize], in screen: CGRect, gap: CGFloat = 14) -> [CGRect] {
        var taken = boxes, out: [CGRect] = []
        for (b, s) in zip(boxes, sizes) {
            let spots = [
                CGPoint(x: b.maxX + gap, y: b.midY - s.height / 2), CGPoint(x: b.midX - s.width / 2, y: b.maxY + gap),
                CGPoint(x: b.minX - gap - s.width, y: b.midY - s.height / 2), CGPoint(x: b.midX - s.width / 2, y: b.minY - gap - s.height),
            ]
            func inside(_ p: CGPoint) -> CGRect {
                CGRect(x: min(max(p.x, screen.minX + 8), max(screen.minX + 8, screen.maxX - s.width - 8)),
                       y: min(max(p.y, screen.minY + 8), max(screen.minY + 8, screen.maxY - s.height - 8)), width: s.width, height: s.height)
            }
            let options = spots.map(inside)
            var r = options.first { o in !taken.contains { $0.intersects(o) } } ?? options[0]
            // Everything near is busy: slide down until there is room.
            var tries = 0
            while taken.contains(where: { $0.intersects(r) }), tries < 40 {
                r.origin.y += s.height / 2 + 4; tries += 1
                if r.maxY > screen.maxY - 8 { r.origin.y = screen.minY + 8 }
            }
            taken.append(r); out.append(r)
        }
        return out
    }
    /// The middle of the screen, then outward to the first free place; the middle again if it is full.
    public static func placeBeside(_ size: CGSize, avoiding taken: [CGRect], in screen: CGRect) -> CGRect {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height) }
        let middle = at(screen.midX, screen.midY)
        for dy in [0.0, -1, 1] { for dx in [0.0, 1, -1, 2, -2] {
            let r = at(screen.midX + dx * (size.width + 24), screen.midY + dy * (size.height + 24))
            if screen.contains(r), !taken.contains(where: { $0.intersects(r) }) { return r }
        } }
        return middle
    }
    /// The longer explanation: low and centred if free, otherwise the first clear spot, otherwise where it hides least.
    public static func placeCard(_ size: CGSize, avoiding taken: [CGRect], in screen: CGRect) -> CGRect {
        let xs = [screen.midX - size.width / 2, screen.minX + 24, screen.maxX - size.width - 24]
        let ys = [screen.maxY - size.height - 90, screen.midY - size.height / 2, screen.minY + 120, screen.maxY - size.height - 16]
        let options = ys.flatMap { y in xs.map { CGRect(origin: CGPoint(x: $0, y: y), size: size) } }
        func hidden(_ r: CGRect) -> CGFloat { taken.reduce(0) { let i = $1.intersection(r.insetBy(dx: -8, dy: -8)); return $0 + (i.isNull ? 0 : i.width * i.height) } }
        return options.first { hidden($0) == 0 } ?? options.min { hidden($0) < hidden($1) }!
    }
    public static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        return (Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
    }
    /// Black or white, whichever reads better on this colour.
    public static func darkText(on c: (r: Double, g: Double, b: Double)) -> Bool { 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.55 }
}
