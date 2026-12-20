import AppKit
import CoreImage
import Foundation
import ScreenCaptureKit
import SlipstreamCore

func now() -> Double { ProcessInfo.processInfo.systemUptime }

/// Keeps the newest frame in memory, so looking at the screen costs only a JPEG encode.
/// macOS reports which regions changed, which tells us when the screen has settled.
final class Screen: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "slipstream.screen", qos: .userInteractive)
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private var stream: SCStream?
    private var filter: SCContentFilter?
    private var frame: CVPixelBuffer?
    private var changedAt = 0.0
    private var frames = 0
    private var currentMap: ScreenMap?
    private var current: CGDirectDisplayID?
    /// The one app in the picture, or nil for everything on the display.
    private var scope: pid_t?
    private var starting: (id: CGDirectDisplayID, task: Task<Void, Error>)?

    /// The display showing the front app's window, so a second monitor works too.
    static func activeDisplay() -> CGDirectDisplayID {
        func display(_ p: CGPoint) -> CGDirectDisplayID? {
            var id = CGDirectDisplayID(), n: UInt32 = 0
            return CGGetDisplaysWithPoint(p, 1, &id, &n) == .success && n > 0 ? id : nil
        }
        if let pid = Agent.front?.processIdentifier,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
           let w = list.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }),
           let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
           let id = display(CGPoint(x: r.midX, y: r.midY)) { return id }
        return CGEvent(source: nil).flatMap { display($0.location) } ?? CGMainDisplayID()
    }

    var map: ScreenMap? { lock.withLock { currentMap } }
    private var latest: CVPixelBuffer? { lock.withLock { frame } }

    /// Safe to call from several places at once: they share one start.
    func start(on id: CGDirectDisplayID = Screen.activeDisplay()) async throws {
        let want = Work.scope
        if lock.withLock({ stream != nil && scope != want }) { await stop() }
        let task = lock.withLock { () -> Task<Void, Error>? in
            if let s = starting, s.id == id { return s.task }
            if stream != nil, current == id { return nil }
            let before = starting?.task
            let t = Task {
                _ = try? await before?.value
                await self.stop()
                try await self.open(id)
            }
            starting = (id, t)
            return t
        }
        guard let task else { return }
        defer { lock.withLock { if starting?.task == task { starting = nil } } }
        try await task.value
    }
    private func open(_ id: CGDirectDisplayID) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) ?? content.displays.first else {
            throw ActionError("No display to capture")
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let only = Work.scope
        let f: SCContentFilter
        if let only {
            guard let a = content.applications.first(where: { $0.processID == only }) else { throw ActionError("That app has no window to look at") }
            // Windows in front of it are left out, so it is seen whole even while something covers it.
            f = SCContentFilter(display: display, including: [a], exceptingWindows: [])
        } else { f = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []) }
        let bounds = CGDisplayBounds(display.displayID)
        let size = ScreenMap.imageSize(for: bounds.size)
        let c = SCStreamConfiguration()
        c.width = Int(size.width); c.height = Int(size.height)
        c.minimumFrameInterval = CMTime(value: 1, timescale: 20)
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.showsCursor = true
        c.queueDepth = 4
        let s = SCStream(filter: f, configuration: c, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        lock.withLock { shape = c; stream = s; filter = f; scope = only; current = id; currentMap = ScreenMap(image: size, display: bounds) }
        // A display where nothing moves may send no frame at all; then one still picture stands in until it does.
        let began = now()
        var snaps = 0
        while latest == nil {
            // One try at 1 s and, if that failed, one more at 1.8 s.
            if snaps < 2, now() - began > (snaps == 0 ? 1 : 1.8) {
                snaps += 1
                if let sb = try? await SCScreenshotManager.captureSampleBuffer(contentFilter: f, configuration: c), let pb = CMSampleBufferGetImageBuffer(sb) {
                    lock.withLock { if frame == nil { frame = pb; frames += 1 } }
                    Metrics.event("still screen: used a snapshot")
                }
            }
            if latest == nil, now() - began > 2.5 { await stop(); throw ActionError("Screen capture started but sent no picture") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    func stop() async {
        let s = lock.withLock { () -> SCStream? in
            let s = stream
            stream = nil; frame = nil
            return s
        }
        try? await s?.stopCapture()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock { self.stream = nil; frame = nil }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = CMSampleBufferGetImageBuffer(sb),
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let rects = (info[.dirtyRects] as? [Any] ?? []).compactMap { CGRect(dictionaryRepresentation: $0 as! CFDictionary) }
        let area = rects.reduce(0) { $0 + $1.width * $1.height }
        let total = CGFloat(CVPixelBufferGetWidth(pb) * CVPixelBufferGetHeight(pb))
        lock.withLock {
            frame = pb; frames += 1
            // A blinking caret is not a change worth waiting for.
            if rects.isEmpty || area / total > 0.0005 { changedAt = now() }
        }
    }

    /// Returns as soon as the screen is quiet instead of sleeping a fixed time.
    func settle(since t: Double, max limit: Double = 0.6, least: Double = 0) async throws {
        if least > 0 { try await Task.sleep(for: .seconds(least)) }
        while now() - t < limit {
            let c = lock.withLock { changedAt }
            if c > t { if now() - c > 0.08 { return } } else if now() - t > 0.18 { return }
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    private var shape: SCStreamConfiguration?
    private func pace(_ fps: Int32) async {
        let (s, c) = lock.withLock { (stream, shape) }
        guard let s, let c else { return }
        c.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        try? await s.updateConfiguration(c)
    }
    var lastChange: Double { lock.withLock { changedAt } }
    /// Capturing now, on the display under this point (global coordinates, top left).
    func watching(_ p: CGPoint) -> Bool { lock.withLock { stream != nil && frame != nil && (currentMap?.display.contains(p) ?? false) } }
    /// Runs `work` on each new frame as soon as it arrives, without copying or encoding it.
    func eachFrame(_ work: (CVPixelBuffer) async throws -> Bool) async throws {
        // Following something needs every frame the display has; looking at a page does not.
        await pace(60)
        defer { Task { await self.pace(20) } }
        var seen = -1
        while !Task.isCancelled {
            let (pb, n) = lock.withLock { (frame, frames) }
            if n != seen, let pb { seen = n; if try await !work(pb) { return } } else { try await Task.sleep(for: .milliseconds(2)) }
        }
    }
    private var given: (pb: CVPixelBuffer, at: Double)?
    /// Whether what lies around a point differs from the last picture handed out. A young picture is trusted.
    func stale(at p: CGPoint, after: Double = 1.5) -> Bool {
        let (old, new) = lock.withLock { (given, frame) }
        guard let old, let new, old.pb !== new, now() - old.at > after else { return false }
        let w = CVPixelBufferGetWidth(new), h = CVPixelBufferGetHeight(new)
        guard w == CVPixelBufferGetWidth(old.pb), h == CVPixelBufferGetHeight(old.pb) else { return true }
        for b in [old.pb, new] { CVPixelBufferLockBaseAddress(b, .readOnly) }
        defer { for b in [old.pb, new] { CVPixelBufferUnlockBaseAddress(b, .readOnly) } }
        guard let a = CVPixelBufferGetBaseAddress(old.pb)?.assumingMemoryBound(to: UInt8.self), let b = CVPixelBufferGetBaseAddress(new)?.assumingMemoryBound(to: UInt8.self) else { return false }
        let ra = CVPixelBufferGetBytesPerRow(old.pb), rb = CVPixelBufferGetBytesPerRow(new)
        var off = 0, n = 0
        for y in max(0, Int(p.y) - 8)...max(0, min(h - 1, Int(p.y) + 8)) {
            for x in max(0, Int(p.x) - 8)...max(0, min(w - 1, Int(p.x) + 8)) {
                n += 1
                if (0..<3).contains(where: { abs(Int(a[y * ra + x * 4 + $0]) - Int(b[y * rb + x * 4 + $0])) > 24 }) { off += 1 }
            }
        }
        // The pointer or a hover tint may touch a few of them.
        return n > 0 && Double(off) / Double(n) > 0.25
    }
    /// Nothing on screen has moved since the last picture handed out (a blinking caret does not count).
    var unchangedSinceGiven: Bool {
        lock.withLock {
            guard let g = given, let f = frame, CVPixelBufferGetWidth(f) == CVPixelBufferGetWidth(g.pb), CVPixelBufferGetHeight(f) == CVPixelBufferGetHeight(g.pb) else { return false }
            return changedAt <= g.at
        }
    }
    func jpeg() throws -> Data {
        guard let pb = latest else { throw ActionError("No screen picture yet") }
        lock.withLock { given = (pb, now()) }
        let img = CIImage(cvPixelBuffer: pb)
        return try encode(masked(img, showing: map?.display))
    }
    /// Password fields blacked out, in a picture of `source` (global points).
    private func masked(_ img: CIImage, showing source: CGRect?) -> CIImage {
        guard let source else { return img }
        let rs = Mask.rects(SecureFields.current(), source: source, size: img.extent.size)
        return rs.reduce(img) { CIImage(color: .black).cropped(to: $1.offsetBy(dx: img.extent.minX, dy: img.extent.minY)).composited(over: $0) }
    }
    /// The part of the screen a zoom or crop of `r` (picture pixels) shows, in global points.
    private static func area(_ r: CGRect, _ m: ScreenMap) -> CGRect {
        let k = m.display.width / m.image.width
        return CGRect(x: m.display.minX + r.minX * k, y: m.display.minY + r.minY * k, width: r.width * k, height: r.height * k)
    }

    func zoom(_ r: CGRect) async throws -> Data {
        guard let m = map, let f = lock.withLock({ filter }) else { throw ActionError("Screen capture is not running") }
        let r = r.intersection(CGRect(origin: .zero, size: m.image))
        guard r.width >= 1, r.height >= 1 else { throw ActionError("zoom region is off screen") }
        let k = m.display.width / m.image.width
        let c = SCStreamConfiguration()
        c.sourceRect = CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k)
        let fit = min(m.image.width / r.width, m.image.height / r.height)
        c.width = max(1, Int(r.width * fit)); c.height = max(1, Int(r.height * fit))
        c.showsCursor = false
        return try encode(masked(CIImage(cgImage: try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)), showing: Self.area(r, m)))
    }

    /// A part of the screen at the sharpness the display has, without the pointer.
    func crop(_ r: CGRect) async throws -> Data {
        guard let m = map, let f = lock.withLock({ filter }) else { throw ActionError("Screen capture is not running") }
        let r = r.intersection(CGRect(origin: .zero, size: m.image))
        guard r.width >= 2, r.height >= 2 else { throw ActionError("nothing to copy in that region") }
        let k = m.display.width / m.image.width, c = SCStreamConfiguration()
        c.sourceRect = CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k)
        let sharp = k * CGFloat(f.pointPixelScale)
        c.width = max(1, Int(r.width * sharp)); c.height = max(1, Int(r.height * sharp))
        c.showsCursor = false
        let img = masked(CIImage(cgImage: try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)), showing: Self.area(r, m))
        guard let d = ci.pngRepresentation(of: img, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { throw ActionError("Could not make the picture") }
        return d
    }

    private func encode(_ img: CIImage) throws -> Data {
        let q = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let d = ci.jpegRepresentation(of: img, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [q: 0.7]) else {
            throw ActionError("Could not encode the screen picture")
        }
        return d
    }
}
