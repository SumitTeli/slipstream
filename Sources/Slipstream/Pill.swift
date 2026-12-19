import SlipstreamCore
import SwiftUI

enum Phase: Equatable {
    case idle, listening, working, done, failed
    var tint: Color {
        switch self {
        case .idle: return Color(red: 0.55, green: 0.80, blue: 0.78)
        case .listening: return Color(red: 0.30, green: 0.93, blue: 0.80)
        case .working: return Color(red: 0.36, green: 0.72, blue: 1.00)
        case .done: return Color(red: 0.45, green: 0.90, blue: 0.50)
        case .failed: return Color(red: 1.00, green: 0.70, blue: 0.28)
        }
    }
}

/// A closed liquid outline. `sway` is how far it leaves a circle.
struct Drop: Shape {
    var time: Double
    var sway: Double
    var lobes: Double = 6
    var animatableData: Double { get { sway } set { sway = newValue } }
    func path(in r: CGRect) -> Path {
        let n = 72, base = Double(min(r.width, r.height)) / 2 / (1 + max(0, sway) * 1.5)
        let pts: [CGPoint] = (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            let slow: Double = sin(lobes * a + time * 1.1)
            let cross: Double = 0.3 * sin(2 * a - time * 1.7 + 1)
            let fine: Double = 0.12 * sin((lobes + 2) * a + time * 2.3)
            let d = base * (1 + sway * (slow + cross + fine) * 0.75)
            return CGPoint(x: r.midX + CGFloat(cos(a) * d), y: r.midY + CGFloat(sin(a) * d))
        }
        var p = Path()
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n { p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
        p.closeSubpath()
        return p
    }
}

/// The living mark: it ripples with your voice, churns while working, and settles round when finished.
struct Orb: View {
    let phase: Phase
    let level: Double
    var awake = true
    @Environment(\.accessibilityReduceMotion) private var still
    private var colors: [Color] {
        phase == .failed
            ? [Color(red: 1, green: 0.93, blue: 0.72), Color(red: 1, green: 0.70, blue: 0.30), Color(red: 0.82, green: 0.36, blue: 0.16)]
            : [Color(red: 0.90, green: 1.00, blue: 0.88), Color(red: 0.24, green: 0.86, blue: 0.62), Color(red: 0.02, green: 0.40, blue: 0.38)]
    }
    private var sway: Double {
        switch phase {
        case .idle: return 0.05
        case .listening: return 0.055 + 0.10 * level
        case .working: return 0.085
        case .done, .failed: return 0.015
        }
    }
    var body: some View {
        // Asleep when idle, so it costs nothing until you look at it.
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still || phase == .done || phase == .failed || (phase == .idle && !awake))) { c in
            let t = c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000) * (phase == .working ? 2.2 : 1.2)
            blob(still ? 0 : t)
        }
        .overlay {
            if phase == .done || phase == .failed {
                Image(systemName: phase == .done ? "checkmark" : "exclamationmark")
                    .font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
                    .shadow(color: colors[2], radius: 3)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .accessibilityHidden(true)
    }
    private func mesh(_ t: Double) -> MeshGradient {
        let x = Float(0.5 + 0.24 * sin(t * 0.9)), y = Float(0.5 + 0.24 * cos(t * 0.7))
        return MeshGradient(width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [x, y], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [colors[0], colors[1], colors[1], colors[1], colors[0].mix(with: colors[1], by: 0.35), colors[2], colors[1], colors[2], colors[2]])
    }
    /// Rings leave the drop and fade, wider and brighter the louder you talk.
    private func ripples(_ t: Double) -> some View {
        ForEach(0..<3, id: \.self) { i in
            let age = (t * 0.55 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            Drop(time: t + Double(i), sway: sway)
                .stroke(colors[1], lineWidth: 2.2 * (1 - age) + 0.4)
                .scaleEffect(1 + age * (0.45 + 0.55 * level))
                .opacity((1 - age) * (0.3 + 0.6 * level))
        }
    }
    private func blob(_ t: Double) -> some View {
        ZStack {
            if phase == .listening, !still { ripples(t) }
            Drop(time: t, sway: sway).fill(colors[1].opacity(0.55)).blur(radius: 9).scaleEffect(1.02 + 0.12 * level)
            Drop(time: t, sway: sway).fill(mesh(t))
            // A second, slower sheet inside gives depth.
            Drop(time: -t * 0.8 + 2, sway: sway * 1.5).fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .scaleEffect(0.68).blur(radius: 1.2).blendMode(.softLight)
            Drop(time: -t * 0.6, sway: sway * 1.3).fill(colors[2].opacity(0.45)).scaleEffect(0.42).blur(radius: 4).offset(x: 2, y: 3)
            Ellipse().fill(.white.opacity(0.75)).frame(width: 13, height: 7).blur(radius: 2.5).rotationEffect(.degrees(-28)).offset(x: -8, y: -11)
            Drop(time: t, sway: sway).stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
        }
        .scaleEffect(1 + 0.16 * level)
    }
}

struct Shimmer: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        if on, !still {
            content.foregroundStyle(.white.opacity(0.55)).overlay {
                TimelineView(.animation) { c in
                    let x = (c.date.timeIntervalSinceReferenceDate / 1.5).truncatingRemainder(dividingBy: 1) * 2.2 - 0.6
                    LinearGradient(colors: [.clear, .white, .clear], startPoint: .init(x: x - 0.3, y: 0), endPoint: .init(x: x + 0.3, y: 0))
                }.mask(content)
            }
        } else { content.foregroundStyle(.white) }
    }
}

struct Shake: GeometryEffect {
    var n: CGFloat
    var animatableData: CGFloat { get { n } set { n = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform { .init(.init(translationX: 5 * sin(n * .pi * 4), y: 0)) }
}

/// A sound wave of what the microphone just heard. It never goes fully flat, so you can tell it is listening.
struct Wave: View {
    let levels: [Double]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(levels.indices, id: \.self) { i in
                Capsule().fill(LinearGradient(colors: [.white, Phase.listening.tint], startPoint: .top, endPoint: .bottom))
                    .frame(width: 2.5, height: 3 + 17 * levels[i]).opacity(0.35 + 0.65 * Double(i) / Double(levels.count))
            }
        }
        .frame(height: 20).animation(.linear(duration: 0.06), value: levels)
        .accessibilityHidden(true)
    }
}

struct PillButton: ButtonStyle {
    var strong = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(strong ? .black : .white)
            .padding(.horizontal, 12).frame(height: 26)
            .background(strong ? Color.white : .white.opacity(0.14), in: Capsule())
            .scaleEffect(c.isPressed ? 0.96 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed)
    }
}

struct PillView: View {
    @Bindable var m: Model
    /// Told by the app, since the window itself sees the pointer only while it is over the bar.
    private var hover: Bool { m.over }
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    private var setup: Bool { m.phase == .idle && !m.missing.isEmpty }
    private var open: Bool { m.typing || m.question != nil || setup }
    /// Nothing to say means nothing but the drop on screen.
    private var showBar: Bool { open || m.phase != .idle || hover || m.showHint || m.watch != nil }
    private var orbSize: CGFloat { m.phase == .idle && !showBar ? 34 : 50 }
    private var title: String {
        if let q = m.question { return q + "?" }
        switch m.phase {
        case .idle: return setup ? "Finish setting up" : m.watch != nil ? m.watch! : m.talkHint
        case .listening: return m.saying.isEmpty ? (m.watch ?? (m.open ? "Listening until you tap again" : "Listening\u{2026}")) : m.saying
        default: return m.line
        }
    }
    private var spring: Animation { still ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.16) }

    var body: some View {
        VStack(spacing: -7) {
            Button { m.tap() } label: {
                Orb(phase: m.question == nil ? m.phase : .idle, level: m.level, awake: hover)
                    .frame(width: orbSize, height: orbSize).contentShape(Circle())
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { m.areas[0] = $0 }
            }
            .buttonStyle(.plain).zIndex(1)
            .accessibilityLabel(m.phase == .listening ? "Finish talking" : m.phase == .working ? "Stop" : "Talk to Slipstream")
            if showBar { bar.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { m.areas[1] = $0 }.onDisappear { m.areas[1] = .zero }.transition(.scale(scale: 0.9, anchor: .top).combined(with: .opacity)) }
        }
        .modifier(Shake(n: still ? 0 : CGFloat(m.shakes)))
        .animation(spring, value: m.phase).animation(spring, value: showBar).animation(spring, value: open)
        .animation(.easeOut(duration: 0.18), value: title)
        .animation(.easeOut(duration: 0.12), value: m.level)
        .animation(.easeOut(duration: 0.4), value: m.shakes)
        .padding(.top, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if m.phase == .listening { Wave(levels: m.wave).transition(.opacity) }
                Text(title).font(.system(size: 14, weight: .medium))
                    .lineLimit(m.phase == .done || m.phase == .failed ? 8 : 2).truncationMode(m.phase == .listening ? .head : .tail)
                    .frame(width: title.count > 44 ? (m.phase == .listening ? 260 : 320) : nil, alignment: .leading).fixedSize(horizontal: title.count <= 44, vertical: true)
                    .modifier(Shimmer(on: m.phase == .working && m.question == nil))
                if open { Spacer(minLength: 0) }
                if m.phase == .working || m.phase == .listening || m.watch != nil {
                    Button { m.phase == .idle ? m.endWatch() : m.stop() } label: {
                        RoundedRectangle(cornerRadius: 2.5).fill(.black).frame(width: 9, height: 9).frame(width: 22, height: 22).background(.white, in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel("Stop")
                } else {
                    Button { m.typing.toggle() } label: {
                        Image(systemName: m.typing ? "chevron.up" : "keyboard").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                            .frame(width: 22, height: 22).contentShape(Circle())
                    }.buttonStyle(.plain).accessibilityLabel(m.typing ? "Hide typing" : "Type instead")
                }
            }
            if m.question != nil {
                HStack(spacing: 8) {
                    Button("Allow once") { m.reply(true) }.buttonStyle(PillButton(strong: true))
                    Button("Don\u{2019}t allow") { m.reply(false) }.buttonStyle(PillButton())
                }
            } else if setup {
                ForEach(m.missing, id: \.self) { need in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(need.rawValue).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                            Text(need.why).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                        }
                        Spacer(minLength: 12)
                        Button(need == .key ? "Add" : "Allow") { m.fix(need) }.buttonStyle(PillButton(strong: true))
                    }
                }
                if m.missing.contains(.screen) { Button("Restart after allowing") { m.restart() }.buttonStyle(PillButton()) }
            }
            if m.typing {
                TextField("", text: $m.draft, prompt: Text("Ask for anything on your Mac").foregroundStyle(.white.opacity(0.55)))
                    .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(.white).focused($typing)
                    .onSubmit { m.submit() }.onExitCommand { m.typing = false }
                    .onAppear { m.takeFocus(); typing = true }
            }
        }
        .padding(.leading, 16).padding(.trailing, open ? 14 : 7).padding(.top, open ? 14 : 7).padding(.bottom, open ? 14 : 7)
        .frame(width: open ? 350 : nil, alignment: .leading)
        // Tinted dark so white text stays readable over a white page.
        .glassEffect(.regular.tint(.black.opacity(0.3)), in: RoundedRectangle(cornerRadius: open ? 24 : 19, style: .continuous))
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
    }
}
