import CoreGraphics

/// Where password fields fall in a picture, so they can be blacked out before it leaves the Mac.
/// The idea follows Freefall's SecureFieldMask.swift (MIT License, Copyright (c) 2026 Freefall contributors).
public enum Mask {
    /// `fields` are in global screen points (origin top left); `source` is the part of the screen the picture shows, in the same points.
    /// The result is in the picture's own pixels with the origin bottom left, as Core Image draws.
    public static func rects(_ fields: [CGRect], source: CGRect, size: CGSize, pad: CGFloat = 4) -> [CGRect] {
        guard source.width > 0, source.height > 0, size.width > 0, size.height > 0 else { return [] }
        let sx = size.width / source.width, sy = size.height / source.height
        return fields.compactMap { f in
            guard f.width > 0, f.height > 0, f.origin.x.isFinite, f.origin.y.isFinite else { return nil }
            let g = f.insetBy(dx: -pad, dy: -pad).intersection(source)
            guard !g.isNull, g.width > 0, g.height > 0 else { return nil }
            let h = g.height * sy, top = (g.minY - source.minY) * sy
            return CGRect(x: (g.minX - source.minX) * sx, y: size.height - top - h, width: g.width * sx, height: h)
        }
    }
}
