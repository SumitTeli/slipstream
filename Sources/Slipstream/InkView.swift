import AppKit
import SlipstreamCore
import SwiftUI

struct Note: Identifiable, Equatable { let id: String; var text: String; var at: CGPoint? }

struct Art: Identifiable { let id: String, image: NSImage; var center: CGPoint?; let width: CGFloat }
/// Appears from left to right, as if being painted.
private struct Painted: View {
    let image: NSImage
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Image(nsImage: image).resizable().scaledToFit()
            .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * (still ? 1 : shown)) } }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4).onAppear { withAnimation(.easeInOut(duration: 0.45)) { shown = 1 } }
    }
}

@MainActor @Observable final class InkModel {
    var art: [Art] = []
    var notes: [Note] = []
    var sketches: [Sketch] = []
    var scale = 1.0
    var marks: [Mark] = []
    var card: String?
    var origin = CGPoint.zero
    var size = CGSize.zero
    var hex = Settings.ink
    var color: Color { Ink.rgb(hex).map { Color(red: $0.r, green: $0.g, blue: $0.b) } ?? .mint }
    var text: Color { Ink.rgb(hex).map { Ink.darkText(on: $0) ? .black : .white } ?? .black }
}

/// A rounded box that draws itself on, like a pen going round.
private struct Outline: View {
    let box: CGRect
    let color: Color
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).trim(from: 0, to: still ? 1 : drawn)
            .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.10)).opacity(drawn))
            .shadow(color: .black.opacity(0.35), radius: 3).shadow(color: color.opacity(0.55), radius: 9)
            .frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
            .onAppear { withAnimation(.easeInOut(duration: 0.45)) { drawn = 1 } }
    }
}

/// A short line from the label to the box it talks about.
private struct Pointer: Shape {
    let from: CGRect, to: CGRect
    func path(in _: CGRect) -> Path {
        func edge(_ r: CGRect, toward p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, r.minY), r.maxY)) }
        let a = edge(from, toward: CGPoint(x: to.midX, y: to.midY)), b = edge(to, toward: a), d = hypot(b.x - a.x, b.y - a.y)
        guard d > 20 else { return Path() }
        var p = Path()
        let u = CGPoint(x: (b.x - a.x) / d, y: (b.y - a.y) / d), tip = CGPoint(x: b.x - u.x * 4, y: b.y - u.y * 4)
        p.move(to: a); p.addLine(to: tip)
        for s in [-1.0, 1.0] { p.move(to: tip); p.addLine(to: CGPoint(x: tip.x - u.x * 10 + u.y * 7 * s, y: tip.y - u.y * 10 - u.x * 7 * s)) }
        return p
    }
}

private struct Stroke: Shape {
    let s: Sketch, origin: CGPoint
    func path(in _: CGRect) -> Path {
        let p = s.points.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
        var out = Path()
        switch s.kind {
        case .circle: out.addEllipse(in: CGRect(x: p[0].x - s.radius, y: p[0].y - s.radius, width: s.radius * 2, height: s.radius * 2))
        case .box: out.addRoundedRect(in: CGRect(x: p[0].x, y: p[0].y, width: p[1].x - p[0].x, height: p[1].y - p[0].y), cornerSize: CGSize(width: 8, height: 8))
        case .line, .arrow:
            out.move(to: p[0]); out.addLine(to: p[1])
            let d = hypot(p[1].x - p[0].x, p[1].y - p[0].y)
            if s.kind == .arrow, d > 1 {
                let u = CGPoint(x: (p[1].x - p[0].x) / d, y: (p[1].y - p[0].y) / d), h = min(22, d * 0.4)
                for k in [-0.6, 0.6] { out.move(to: p[1]); out.addLine(to: CGPoint(x: p[1].x - u.x * h + u.y * h * k, y: p[1].y - u.y * h - u.x * h * k)) }
            }
        case .path:
            // Smooth through the points, like a hand would.
            out.move(to: p[0])
            for i in 1..<p.count {
                let mid = CGPoint(x: (p[i - 1].x + p[i].x) / 2, y: (p[i - 1].y + p[i].y) / 2)
                i == 1 ? out.addLine(to: mid) : out.addQuadCurve(to: mid, control: p[i - 1])
            }
            out.addLine(to: p[p.count - 1])
        }
        return out
    }
}
private struct Drawn: View {
    let s: Sketch, origin: CGPoint, color: Color
    @State private var done = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Stroke(s: s, origin: origin).trim(from: 0, to: still ? 1 : done).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.5), radius: 3, y: 1).onAppear { withAnimation(.easeOut(duration: 0.4)) { done = 1 } }
    }
}

struct InkView: View {
    let m: InkModel
    private func note(_ n: Note) -> some View {
        Text(n.text).font(.system(size: 26 * m.scale, weight: .bold, design: .rounded)).foregroundStyle(m.color).contentTransition(.numericText())
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black.opacity(0.85), radius: 1.5).shadow(color: .black.opacity(0.5), radius: 7, y: 2).transition(.scale(scale: 0.8).combined(with: .opacity))
    }
    private func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -m.origin.x, dy: -m.origin.y) }
    private static func measure(_ s: String, width: CGFloat) -> CGSize {
        let b = (s as NSString).boundingRect(with: CGSize(width: width, height: 400), options: [.usesLineFragmentOrigin], attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold)])
        return CGSize(width: ceil(b.width) + 4, height: ceil(b.height))
    }
    var body: some View {
        let boxes = m.marks.map { local($0.box).insetBy(dx: -6, dy: -5) }
        let sizes = m.marks.map { k -> CGSize in let s = Self.measure(k.label, width: 260); return CGSize(width: s.width + 52, height: s.height + 18) }
        let spots = Ink.place(boxes, sizes: sizes, in: CGRect(origin: .zero, size: m.size))
        ZStack(alignment: .topLeading) {
            ForEach(m.art) { a in
                Painted(image: a.image).frame(width: a.width * m.scale, height: a.width * m.scale).id("\(a.id)\(ObjectIdentifier(a.image).hashValue)")
                    .position(x: (a.center?.x).map { $0 - m.origin.x } ?? m.size.width / 2, y: (a.center?.y).map { $0 - m.origin.y } ?? m.size.height / 2).transition(.opacity)
            }
            ForEach(m.sketches) { Drawn(s: $0, origin: m.origin, color: m.color).id("\($0.id)\($0.points)") }
            ForEach(Array(m.marks.enumerated()), id: \.element.id) { i, k in
                Outline(box: boxes[i], color: m.color)
                Pointer(from: spots[i], to: boxes[i]).stroke(m.color, style: StrokeStyle(lineWidth: 3, lineCap: .round)).shadow(color: .black.opacity(0.3), radius: 2)
                HStack(spacing: 8) {
                    Text("\(i + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(m.color).frame(width: 22, height: 22).background(m.text, in: Circle())
                    Text(k.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(m.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10).frame(width: sizes[i].width, height: sizes[i].height)
                .background(m.color, in: RoundedRectangle(cornerRadius: 13, style: .continuous)).shadow(color: .black.opacity(0.3), radius: 8, y: 3)
                .position(x: spots[i].midX, y: spots[i].midY).transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            VStack(alignment: .leading, spacing: 8 * m.scale) { ForEach(m.notes.filter { $0.at == nil }) { note($0) } }.padding(.leading, 44).padding(.top, 70)
            ForEach(m.notes.filter { $0.at != nil }) { n in note(n).position(x: n.at!.x - m.origin.x, y: n.at!.y - m.origin.y) }
            if let c = m.card {
                let t = Self.measure(c, width: 420), at = Ink.placeCard(CGSize(width: t.width + 40, height: t.height + 30), avoiding: boxes + spots, in: CGRect(origin: .zero, size: m.size))
                Text(c).font(.system(size: 15)).foregroundStyle(.white).multilineTextAlignment(.leading)
                    .frame(width: at.width - 36, alignment: .leading).fixedSize(horizontal: false, vertical: true).frame(width: at.width, height: at.height)
                    .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(m.color.opacity(0.7), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    .position(x: at.midX, y: at.midY).transition(.scale(scale: 0.95).combined(with: .opacity))
            }
        }
        .frame(width: m.size.width, height: m.size.height, alignment: .topLeading)
        .animation(.spring(duration: 0.35, bounce: 0.12), value: m.marks).animation(.spring(duration: 0.3, bounce: 0.2), value: m.notes.map(\.text)).animation(.spring(duration: 0.3, bounce: 0.2), value: m.scale).animation(.spring(duration: 0.35, bounce: 0.12), value: m.card).animation(.easeOut(duration: 0.25), value: m.hex)
    }
}

/// The sheet of glass the drawings sit on. Clicks go straight through, and screenshots never include it.
@MainActor final class InkLayer {
    let model = InkModel()
    private let panel: NSPanel
    private var fade: Task<Void, Error>?
    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: InkView(m: model))
    }
    func draw(_ marks: [Mark], card: String?, hold: Double?) {
        fade?.cancel()
        let p = marks.first.map { CGPoint(x: $0.box.midX, y: $0.box.midY) } ?? CGEvent(source: nil)?.location ?? .zero
        var id = CGDirectDisplayID(), n: UInt32 = 0
        if CGGetDisplaysWithPoint(p, 1, &id, &n) != .success || n == 0 { id = CGMainDisplayID() }
        guard let s = NSScreen.screens.first(where: { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id }) else { return }
        let b = CGDisplayBounds(id)
        panel.setFrame(s.frame, display: true)
        model.origin = b.origin; model.size = b.size
        model.marks = marks; model.card = card
        panel.orderFrontRegardless()
        if let hold { fade = Task { try await Task.sleep(for: .seconds(hold)); wipeLesson() } }
    }
    func write(_ name: String, _ text: String?, at: CGPoint?) {
        guard let text else { model.notes.removeAll { $0.id == name }; model.sketches.removeAll { $0.id == name }; model.art.removeAll { $0.id == name }; tidy(); return }
        show(near: at)
        if let i = model.notes.firstIndex(where: { $0.id == name }) { model.notes[i].text = text; if let at { model.notes[i].at = at }; return }
        model.notes.append(Note(id: name, text: text, at: at))
    }
    /// False when macOS cannot draw it, so nobody is told it worked.
    func picture(_ name: String, svg: String, at: CGPoint?, width: CGFloat) -> Bool {
        guard let i = NSImage(data: Data(svg.utf8)), i.isValid, i.size.width > 0 else { return false }
        show(near: at)
        model.art.removeAll { $0.id == name }
        let w = min(max(width, 40), 900), s = w * model.scale
        // Without a place of its own it goes to the middle, or beside what is already there.
        let spot = at ?? {
            let screen = CGRect(origin: .zero, size: model.size)
            let taken = model.art.map { a in CGRect(x: (a.center.map { $0.x - model.origin.x } ?? screen.midX) - a.width * model.scale / 2, y: (a.center.map { $0.y - model.origin.y } ?? screen.midY) - a.width * model.scale / 2, width: a.width * model.scale, height: a.width * model.scale) }
            let r = Ink.placeBeside(CGSize(width: s, height: s), avoiding: taken, in: screen)
            return CGPoint(x: r.midX + model.origin.x, y: r.midY + model.origin.y)
        }()
        model.art.append(Art(id: name, image: i, center: spot, width: w))
        return true
    }
    func sketch(_ s: Sketch) {
        show(near: s.points.first)
        model.sketches.removeAll { $0.id == s.id }
        model.sketches.append(s)
    }
    /// Puts the glass on the right display, unless it already holds something.
    private func show(near p: CGPoint?) {
        fade?.cancel()
        guard model.marks.isEmpty, model.notes.isEmpty, model.sketches.isEmpty, model.art.isEmpty else { return }
        draw(p.map { [Mark(id: -1, box: CGRect(origin: $0, size: .zero), label: "")] } ?? [], card: nil, hold: nil)
        model.marks = []
    }
    func move(_ name: String, to p: CGPoint) {
        withAnimation(.linear(duration: 0.06)) {
            if let i = model.notes.firstIndex(where: { $0.id == name }) { model.notes[i].at = p }
            if let i = model.art.firstIndex(where: { $0.id == name }) { model.art[i].center = p }
        }
    }
    /// Moves something written or drawn earlier to a part of its screen. Corner puts text back in the list.
    func place(_ name: String, _ spot: String) -> Bool {
        let o = model.origin, z = model.size
        let p: CGPoint? = switch spot {
        case "center": CGPoint(x: o.x + z.width / 2, y: o.y + z.height / 2)
        case "top": CGPoint(x: o.x + z.width / 2, y: o.y + z.height * 0.15)
        case "bottom": CGPoint(x: o.x + z.width / 2, y: o.y + z.height * 0.85)
        case "left": CGPoint(x: o.x + z.width * 0.2, y: o.y + z.height / 2)
        case "right": CGPoint(x: o.x + z.width * 0.8, y: o.y + z.height / 2)
        default: nil
        }
        var found = false
        withAnimation(.easeOut(duration: 0.25)) {
            if let i = model.notes.firstIndex(where: { $0.id == name }) { model.notes[i].at = p; found = true }
            if let i = model.art.firstIndex(where: { $0.id == name }) { model.art[i].center = p; found = true }
        }
        return found
    }
    func resize(_ s: String) { model.scale = ["small": 0.65, "medium": 1, "large": 1.7, "huge": 3][s] ?? 1 }
    /// Lessons come and go; written notes stay until they are erased.
    func wipeLesson() { fade?.cancel(); model.marks = []; model.card = nil; tidy() }
    private func tidy() {
        guard model.notes.isEmpty, model.sketches.isEmpty, model.art.isEmpty, model.marks.isEmpty, model.card == nil else { return }
        fade = Task { try await Task.sleep(for: .seconds(0.5)); panel.orderOut(nil) }
    }
    func recolor(_ hex: String) { Settings.store.set(hex, forKey: "ink"); model.hex = hex }
    func clear() {
        fade?.cancel()
        model.marks = []; model.card = nil; model.notes = []; model.sketches = []; model.art = []
        tidy()
    }
}
