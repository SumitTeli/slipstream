import AppKit

/// A pointer that flies to wherever Slipstream acts, so you can always see what it is doing.
/// It only draws: clicks pass through it, and it is never in the screenshots.
@MainActor final class Arrow {
    private let panel: NSPanel
    private let root = CALayer(), arrow = CAShapeLayer(), glow = CALayer()
    private var hide: Task<Void, Error>?
    private var at: CGPoint?
    static let flight = 0.16
    private static let jade = NSColor(red: 0.16, green: 0.82, blue: 0.60, alpha: 1).cgColor

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NSView()
        v.wantsLayer = true
        panel.contentView = v
        root.isGeometryFlipped = true
        v.layer?.addSublayer(root)
        // The tip is the layer's origin, so it lands exactly on the target.
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 6.5, y: 21))
        p.addQuadCurve(to: CGPoint(x: 10.8, y: 20.6), control: CGPoint(x: 8.6, y: 24.5))
        p.addLine(to: CGPoint(x: 13, y: 13.6))
        p.addLine(to: CGPoint(x: 20, y: 11))
        p.addQuadCurve(to: CGPoint(x: 20.6, y: 6.8), control: CGPoint(x: 24, y: 8.8))
        p.closeSubpath()
        arrow.path = p
        arrow.fillColor = Self.jade; arrow.strokeColor = .white; arrow.lineWidth = 1.8; arrow.lineJoin = .round
        arrow.shadowColor = Self.jade; arrow.shadowOpacity = 0.8; arrow.shadowRadius = 9; arrow.shadowOffset = .init(width: 0, height: 2)
        arrow.anchorPoint = .zero; arrow.opacity = 0
        root.addSublayer(arrow)
    }

    /// `p` is in global screen points, measured from the top left like mouse events.
    func fly(to p: CGPoint) {
        hide?.cancel()
        var id = CGDirectDisplayID(), n: UInt32 = 0
        guard CGGetDisplaysWithPoint(p, 1, &id, &n) == .success, n > 0,
              let screen = NSScreen.screens.first(where: { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id }) else { return }
        let b = CGDisplayBounds(id), still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let mouse = CGEvent(source: nil)?.location ?? p
        var from = at ?? mouse
        if !b.contains(from) { from = b.contains(mouse) ? mouse : p }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
        root.frame = CGRect(origin: .zero, size: b.size)
        arrow.contentsScale = screen.backingScaleFactor
        let a = CGPoint(x: from.x - b.minX, y: from.y - b.minY), z = CGPoint(x: p.x - b.minX, y: p.y - b.minY)
        arrow.position = z; arrow.opacity = 1
        CATransaction.commit()
        panel.orderFrontRegardless()
        if !still, hypot(a.x - z.x, a.y - z.y) > 2 {
            // A slight curve reads as a hand moving, not a cursor teleporting.
            let path = CGMutablePath(), d = CGPoint(x: z.x - a.x, y: z.y - a.y)
            path.move(to: a)
            path.addQuadCurve(to: z, control: CGPoint(x: (a.x + z.x) / 2 - d.y * 0.12, y: (a.y + z.y) / 2 + d.x * 0.12))
            let k = CAKeyframeAnimation(keyPath: "position")
            k.path = path; k.duration = Self.flight; k.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.8, 0.3, 1)
            arrow.add(k, forKey: "fly")
        }
        at = p
        hide = Task {
            try await Task.sleep(for: .seconds(2.2))
            CATransaction.begin(); CATransaction.setAnimationDuration(0.35)
            arrow.opacity = 0
            CATransaction.commit()
            at = nil
            try await Task.sleep(for: .seconds(0.5))
            panel.orderOut(nil)
        }
    }

    /// A ring where the click lands, and a small dip of the arrow.
    func press() {
        guard arrow.opacity > 0 else { return }
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: -18, y: -18, width: 36, height: 36), transform: nil)
        ring.fillColor = nil; ring.strokeColor = Self.jade; ring.lineWidth = 2.5; ring.position = arrow.position; ring.opacity = 0
        root.insertSublayer(ring, below: arrow)
        let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.2; grow.toValue = 1.15
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0.95; fade.toValue = 0
        let g = CAAnimationGroup(); g.animations = [grow, fade]; g.duration = 0.45; g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin(); CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.add(g, forKey: nil)
        CATransaction.commit()
        let dip = CAKeyframeAnimation(keyPath: "transform.scale"); dip.values = [1, 0.82, 1]; dip.duration = 0.2
        arrow.add(dip, forKey: "dip")
    }
}
