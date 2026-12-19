import CoreGraphics

/// Maps screenshot pixels to global screen points for one display.
public struct ScreenMap: Equatable, Sendable {
    public let image: CGSize
    public let display: CGRect
    public init(image: CGSize, display: CGRect) { self.image = image; self.display = display }

    /// Both sides stay under the API's limits, so the model's pixels are our pixels.
    public static func imageSize(for display: CGSize, maxEdge: CGFloat = 1280) -> CGSize {
        let k = min(1, maxEdge / max(display.width, display.height))
        return CGSize(width: (display.width * k).rounded(), height: (display.height * k).rounded())
    }
    public func toScreen(_ p: CGPoint) throws -> CGPoint {
        guard p.x.isFinite, p.y.isFinite, abs(p.x) < 1e9, abs(p.y) < 1e9 else { throw ActionError("that is no point on the screen") }
        guard p.x >= 0, p.y >= 0, p.x <= image.width, p.y <= image.height else {
            throw ActionError("(\(Int(p.x)), \(Int(p.y))) is outside the \(Int(image.width))x\(Int(image.height)) screenshot")
        }
        let x = display.minX + p.x * display.width / image.width
        let y = display.minY + p.y * display.height / image.height
        return CGPoint(x: min(x, display.maxX - 1), y: min(y, display.maxY - 1))
    }
    public func toImage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: ((p.x - display.minX) * image.width / display.width).rounded(),
                y: ((p.y - display.minY) * image.height / display.height).rounded())
    }
}
