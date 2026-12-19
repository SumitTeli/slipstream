import Speech
import ServiceManagement
import AppKit
import AVFoundation
import Carbon
import SlipstreamCore
import SwiftUI

enum Need: String, CaseIterable {
    case accessibility = "Accessibility", screen = "Screen Recording", microphone = "Microphone", key = "Claude API key"
    var why: String {
        switch self {
        case .accessibility: return "To click, type and hear the shortcut"
        case .screen: return "To see what is on screen"
        case .microphone: return "To hear you"
        case .key: return "To do anything beyond simple commands"
        }
    }
    var pane: String {
        switch self {
        case .accessibility: return "Privacy_Accessibility"
        case .screen: return "Privacy_ScreenCapture"
        default: return "Privacy_Microphone"
        }
    }
}

@MainActor @Observable final class Model: AgentUI {
    var phase = Phase.idle
    var line = ""
    var heard = ""
    var draft = ""
    var saying: String { open ? talk.fresh(heard) : heard }
    var level = 0.0
    /// The last moments of loudness, newest last, for the moving sound wave.
    var wave = [Double](repeating: 0, count: 18)
    var shakes = 0
    var typing = false
    var missing: [Need] = []
    /// Shown until the first request succeeds; after that the drop alone is enough.
    var showHint = !Settings.store.bool(forKey: "used")
    var question: String?
    /// Listening until told otherwise, instead of only while the key is held.
    var open = false
    /// What it keeps an eye on between requests.
    var watch: String?
    @ObservationIgnored private var answer: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var openedEarly = false
    @ObservationIgnored private var hasKey = false
    @ObservationIgnored private lazy var arrow = Arrow()
    @ObservationIgnored private lazy var ink = InkLayer()
    @ObservationIgnored private var guiding = false
    @ObservationIgnored private var answeredAt = 0.0
    @ObservationIgnored private var askedAt = 0.0
    @ObservationIgnored private var pressedAt = 0.0
    @ObservationIgnored private var lastHeard = 0.0
    @ObservationIgnored var holding = false
    @ObservationIgnored var heldKey: UInt16?
    @ObservationIgnored var letGo: () -> Void = {}
    @ObservationIgnored private var checked = false
    @ObservationIgnored private var waveAt = 0.0
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var fade: Task<Void, Error>?
    @ObservationIgnored private var silence: Task<Void, Error>?
    @ObservationIgnored private var talk = Talk()
    @ObservationIgnored private var ear = SecondEar()
    @ObservationIgnored private var queue: [(text: String, start: Double, also: String?)] = []
    @ObservationIgnored private var page: String?
    @ObservationIgnored private var quiet = Quiet(now: 0)
    @ObservationIgnored private var result = ""
    @ObservationIgnored private var finishing = false
    @ObservationIgnored private var solid: Task<Void, Error>?
    /// Where the drop and the bar are, inside their much larger see-through window.
    @ObservationIgnored var areas: [CGRect] = [.zero, .zero] { didSet { placed() } }
    @ObservationIgnored var placed: () -> Void = {}
    var over = false
    /// Working in the background, so the user is free to click and type.
    var hiding = false
    @ObservationIgnored private var escaped = 0.0
    @ObservationIgnored private var openedAt = 0.0
    @ObservationIgnored private var flushed = ""
    @ObservationIgnored private var stops = 0
    /// The last real answer, kept after the bar has gone.
    @ObservationIgnored var lastAnswer = ""
    /// A failure while still talking, told once the key is let go.
    @ObservationIgnored private var trouble: String?
    @ObservationIgnored private var opening: Task<Void, Error>?
    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    @ObservationIgnored private lazy var agent = Agent(ui: self, layout: Hands.currentLayout())
    /// The idle line on the bar names the key the user chose.
    var talkHint = Settings.talkKey.hint
    @ObservationIgnored private var takeover = Takeover(Settings.tolerance)
    @ObservationIgnored var releaseFocus: () -> Void = {}
    @ObservationIgnored var takeFocus: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var showBar: () -> Void = {}
    @ObservationIgnored var clickThrough: (Bool) -> Void = { _ in }

    nonisolated func status(_ s: String) async { await MainActor.run { if phase == .working { line = s } } }
    func behind(_ on: Bool) async { hiding = on }
    nonisolated func acting(_ on: Bool) async { await MainActor.run {
        solid?.cancel(); solid = nil
        if on { clickThrough(true); return }
        // A posted click arrives a moment later. Turning solid at once made our own Stop button catch it.
        solid = Task { try await Task.sleep(for: .milliseconds(300)); clickThrough(false) }
    } }
    func point(_ p: CGPoint, press: Bool) async {
        if press { arrow.press() } else { arrow.fly(to: p) }
    }
    func draw(_ marks: [Mark], _ card: String?, waiting: Bool) async {
        ink.draw(marks, card: card, hold: waiting ? nil : 25)
        guiding = waiting
        if waiting, phase == .working { line = "Your turn" }
    }
    func recolor(_ hex: String) async { ink.recolor(hex) }
    func write(_ name: String, _ text: String?, at: CGPoint?) async { ink.write(name, text, at: at) }
    func place(_ name: String, _ spot: String) async -> Bool { ink.place(name, spot) }
    func resize(_ size: String) async { ink.resize(size) }
    func move(_ name: String, to p: CGPoint) async { ink.move(name, to: p) }
    func sketch(_ s: Sketch) async { ink.sketch(s) }
    func picture(_ name: String, svg: String, at: CGPoint?, width: CGFloat) async -> Bool { ink.picture(name, svg: svg, at: at, width: width) }
    func watching(_ what: String?) async { watch = what }
    func say(_ s: String) async {
        if phase == .idle || phase == .done { finish(s, .done) }
        if Settings.speak { voice.speak(AVSpeechUtterance(string: s)) } else { NSSound(named: "Glass")?.play() }
    }
    func ask(_ request: String) async {
        guard question == nil, phase != .listening, phase != .working else { return }
        heard = request; typing = false; line = "Thinking"; phase = .working
        showBar()
        enqueue(request)
    }
    func wipe() async { if guiding { guiding = false; ink.wipeLesson() } else { ink.clear() }; if phase == .working { line = "Thinking" } }
    func confirm(_ what: String) async -> Bool {
        // Only one question at a time; the older one counts as a no.
        answer?.resume(returning: false); answer = nil
        question = what; askedAt = now()
        // A question nobody sees would time out as a no.
        showBar(); NSSound(named: "Ping")?.play()
        let timeout = Task { try await Task.sleep(for: .seconds(60)); self.reply(false) }
        defer { timeout.cancel() }
        return await withCheckedContinuation { answer = $0 }
    }
    func reply(_ ok: Bool) {
        // A click or Return already on its way when the question appeared is not a yes. A no always counts.
        if ok, question != nil, now() - askedAt < 0.5 { return }
        if question != nil { answeredAt = now() }
        question = nil
        answer?.resume(returning: ok); answer = nil
    }

    func checkNeeds() {
        var n: [Need] = []
        if !AXIsProcessTrusted() { n.append(.accessibility) }
        if !CGPreflightScreenCaptureAccess() { n.append(.screen) }
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { n.append(.microphone) }
        if !hasKey { n.append(.key) }
        if n != missing || !checked { checked = true; missing = n; Metrics.event("missing: \(n.map(\.rawValue))") }
    }
    func layoutChanged() { let l = Hands.currentLayout(); Task { await agent.setLayout(l) } }
    func keySaved() { hasKey = true; checkNeeds() }
    func fix(_ need: Need) {
        switch need {
        case .key: openSettings(); return
        case .accessibility: AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .screen: CGRequestScreenCaptureAccess()
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                Task { _ = await AVCaptureDevice.requestAccess(for: .audio); checkNeeds() }
                return
            }
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(need.pane)")!)
    }
    /// macOS applies Screen Recording only to a fresh launch.
    func restart() {
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true
        // The new copy waits for this one to close instead of mistaking it for a second copy.
        c.arguments = [SingleInstance.restartFlag, "\(ProcessInfo.processInfo.processIdentifier)"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, _ in DispatchQueue.main.async { NSApp.terminate(nil) } }
    }

    /// Click to talk: it finishes by itself when you go quiet. Click again to stop.
    func tap() {
        switch phase {
        case .idle, .done, .failed: open ? closeOpen("Stopped listening") : talkDown(handsFree: true)
        case .listening: open ? closeOpen("Stopped listening") : talkUp()
        case .working: if question == nil { stop() }
        }
    }
    /// Double-tap the talk key: keep listening. Tap once more, or say "stop listening", to end it.
    func toggleOpen() {
        // A third tap in a hurry is still the same gesture.
        if open { if now() - openedAt > 0.7 { closeOpen("Stopped listening") }; return }
        if question != nil { return }
        open = true; openedAt = now(); flushed = ""
        Metrics.event("always listening on")
        Task { await agent.setOverheard(true) }
        if phase != .listening || listener == nil { talkDown() }
    }
    private func closeOpen(_ why: String) {
        guard open else { return }
        open = false
        Metrics.event("always listening off, \(heard.split(separator: " ").count) words heard in all")
        Task { await agent.setOverheard(false) }
        closeMic(); level = 0
        if job == nil { finish(why, .done) } else { phase = .working }
    }
    /// Runs what was said since the last pause, and keeps the microphone open.
    private func flush(_ app: String?) {
        let said = talk.fresh(heard).trimmingCharacters(in: .whitespacesAndNewlines)
        Metrics.event("heard \(said.split(separator: " ").count) words")
        if Talk.endsListening(said) { closeOpen("Stopped listening"); return }
        if Talk.meansStop(said) { talk.skip(heard); if job != nil || watch != nil { interrupt("said stop"); finish("Stopped", .done) }; return }
        // One stray word is hardly ever a request.
        guard said.split(separator: " ").count > 1 else { return }
        let parts = talk.finish(heard, frontApp: app, page: page), also = ear.take(listener?.other ?? "", rest: talk.fresh(heard))
        parts.forEach { enqueue($0, also: parts.count == 1 ? also : nil) }
    }
    func talkDown(handsFree: Bool = false) {
        guard phase != .listening else { return }
        // Talking never interrupts work in progress; it adds to it.
        voice.stopSpeaking(at: .immediate)
        if question != nil { return }
        talk = Talk(); ear = SecondEar(); finishing = false; trouble = nil
        Metrics.event(job == nil ? "talk start" : "talk start while working")
        pressedAt = now()
        fade?.cancel()
        typing = false
        phase = .listening; heard = ""; level = 0; wave = wave.map { _ in 0 }; openedEarly = false; lastHeard = now(); quiet = Quiet(now: now())
        Task { await agent.prepare(); page = await agent.page() }
        Task { let names = await agent.names(); _ = try? await opening?.value; await listener?.expect(names) }
        closeMic()
        // A new listener each time, so cleaning up an old one can never touch this one.
        let l = Listener()
        listener = l
        opening = Task {
            try await l.start(onLevel: { v in Task { @MainActor in if self.listener === l { self.heardLevel(v) } } },
                              onPartial: { p in Task { @MainActor in if self.phase == .listening || self.open, self.listener === l { self.partial(p) } } })
        }
        let opened = opening
        Task {
            do { try await opened?.value; guard listener === l else { return }; Metrics.event("microphone open: \(l.micName) after \(Int((now() - pressedAt) * 1000)) ms") } catch { Metrics.event("microphone failed: \(error)"); await l.cancel(); if listener === l { listener = nil; open = false; await agent.setOverheard(false); fail(Self.plain(error)) } }
        }
        silence?.cancel()
        silence = Task {
            var up = 0, seen = 0, soundAt = now(), filled = 0.0, mic = MicWatch()
            mic.start(now: now())
            while phase == .listening || open, listener === l {
                try await Task.sleep(for: .milliseconds(70))
                // macOS can lose the key-up, for example while windows change. The key itself is the truth.
                if holding, !open, let k = heldKey {
                    // Either sign of it being down is enough: remapped keyboards do not always report both.
                    let flags = CGEventSource.flagsState(.combinedSessionState).union(CGEventSource.flagsState(.hidSystemState))
                    let down = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(k)) || CGEventSource.keyState(.hidSystemState, key: CGKeyCode(k)) || !flags.isDisjoint(with: [.maskCommand, .maskAlternate, .maskControl])
                    up = down ? 0 : up + 1
                    if up >= 4 { Metrics.event("key was let go without a signal"); holding = false; letGo(); talkUp(); return }
                }
                // Words arrive in bursts, so a real pause needs silence in both the words and the sound.
                let f = l.filledAt.withLock { $0 }
                if f != filled { filled = f; self.quiet.caughtUp(at: f + 0.33) }
                let quiet = self.quiet.length(at: now())
                let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                if l.buffers != seen { seen = l.buffers; soundAt = now(); if mic.sound(now: now()) { Metrics.event("microphone sound is back") } }
                // Always listening, a muted or dead microphone would otherwise look like a quiet room forever.
                if open, mic.check(now: now()) { Metrics.event("microphone gives no sound"); if job == nil { finish("\(l.micName) gives no sound. Check it is not muted, or pick another in Settings", .failed) } }
                // Unplugged, or the Mac slept: start again with whichever microphone works now.
                if open, seen > 0, now() - soundAt > 3 { Metrics.event("microphone went silent, reopening"); closeMic(); phase = .idle; talkDown(); return }
                if open {
                    // "Stop" is acted on at once, also over our own voice: a short pause is enough to know the sentence is only that.
                    let said = talk.fresh(heard)
                    if quiet > 0.4, job != nil || watch != nil || voice.isSpeaking, Talk.meansStop(said) {
                        talk.skip(heard); voice.stopSpeaking(at: .immediate)
                        if job != nil || watch != nil { interrupt("said stop"); finish("Stopped", .done) }
                        continue
                    }
                    // Never answer our own voice.
                    if voice.isSpeaking { talk.skip(heard); continue }
                    if now() - lastHeard > 600 { closeOpen("Stopped listening after 10 quiet minutes"); return }
                    let new = talk.fresh(heard)
                    // Once per pause: a lone word waits for the rest of its sentence, then is dropped.
                    if quiet > 1.8, !new.isEmpty, new != flushed { flushed = new; flush(app); continue }
                    if quiet > 6, !new.isEmpty { talk.skip(heard) }
                }
                // The whole transcript is gone through many times a second, so a long one is swapped for a fresh start in a quiet moment.
                if open, quiet > 2, job == nil, talk.used > 300, talk.fresh(heard).isEmpty { closeMic(); phase = .idle; talkDown(); return }
                // One word from an open room, such as "enter", must not press anything.
                if open, talk.fresh(heard).split(separator: " ").count < 2 { continue }
                // While the key is held, letting go says when it is over, so a pause for thought may last a little longer.
                if let part = talk.ready(heard, quiet: open ? quiet : quiet - 0.25, frontApp: app, page: page) { Metrics.event("running mid-sentence"); Metrics.log("voice_to_start", since: now() - self.quiet.sound(at: now())); enqueue(part, also: ear.take(l.other, rest: talk.fresh(heard))) }
                // Use the gap between the last word and letting go of the key.
                if quiet > 0.2, job == nil, let rest = talk.pending(heard), Quick.parse(rest, frontApp: app, page: page) == nil { let also = ear.fresh(l.other); Task { await agent.speculate(rest, also: also) } }
                if handsFree, heard.isEmpty ? now() - lastHeard > 8 : quiet > 1.3 { talkUp(); return }
            }
        }
    }
    private func heardLevel(_ v: Double) {
        level = max(v, level * 0.82)
        quiet.heard(v, at: now())
        if now() - waveAt > 0.045 { waveAt = now(); wave.removeFirst(); wave.append(level) }
    }
    private func partial(_ p: String) {
        if p != heard {
            heard = p; lastHeard = now(); quiet.words(at: now())
            if watch != nil { let new = talk.fresh(p); if !new.isEmpty { Task { await agent.hear(new) } } }
        }
        if !openedEarly, let app = Quick.early(p) { openedEarly = true; Task { await agent.early(app) } }
    }
    func talkUp() {
        // A quick tap is a slip, not a request.
        if phase == .listening, holding, now() - pressedAt < 0.25 { holding = false; dropMic(); return }
        guard phase == .listening, !open, let listener else { return }
        self.listener = nil
        let released = now()
        phase = .working; level = 0; finishing = true
        if job == nil { line = "Thinking" }
        let opening = opening, stops = stops
        var spoken = talk, ear = ear
        Task {
            do {
                try await opening?.value
                let text = try await listener.finish()
                Metrics.log("speech_final", since: released)
                Metrics.event("talk end, \(text.count) characters, sound: \(listener.heardSound), buffers: \(listener.buffers), loudest: \(Int(listener.peak * 100))%")
                guard self.stops == stops else { return }
                // The key is down again already. What was said before still counts.
                if !finishing {
                    if !Talk.meansStop(text) { spoken.finish(text, frontApp: NSWorkspace.shared.frontmostApplication?.bundleIdentifier, page: page).forEach { enqueue($0, released) } }
                    return
                }
                finishing = false
                if !text.isEmpty { heard = text }
                if Talk.meansStop(text) { stop("said stop"); return }
                let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                let parts = spoken.finish(text, frontApp: app, page: page), also = ear.take(listener.other, rest: "")
                parts.forEach { enqueue($0, released, also: parts.count == 1 ? also : nil) }
                if job == nil {
                    if let t = trouble { trouble = nil; fail(t); return }
                    if spoken.used > 0 { finish(result.isEmpty ? "Done" : result, .done); return }
                    finish(!listener.heardSound ? "\(listener.micName) is silent. Pick another in Settings."
                        : listener.peak < 0.25 ? "Too quiet. Move closer to the \(listener.micName)." : "I didn\u{2019}t catch that", .failed)
                }
            } catch {
                Metrics.event("speech failed: \(error)")
                await listener.cancel()
                if finishing { finishing = false; if job == nil { fail(Self.plain(error)) } }
            }
        }
    }
    func submit() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        draft = ""; typing = false; heard = t
        releaseFocus()
        if job == nil { line = "Thinking" }
        phase = .working
        enqueue(t)
    }
    /// From the History window: ask the same thing again.
    func rerun(_ text: String) {
        guard question == nil, phase != .listening else { NSSound.beep(); return }
        heard = text; typing = false
        if job == nil { line = "Thinking" }
        phase = .working
        showBar()
        enqueue(text)
    }
    /// Quitting: end what is running and let go of the mouse and keys, so nothing is left held down.
    func shutDown() {
        interrupt("quit")
        let agent = agent, done = DispatchSemaphore(value: 0)
        Task.detached { await agent.releaseAll(); done.signal() }
        _ = done.wait(timeout: .now() + 0.6)
    }
    /// Requests run in the order they were said. One that arrives mid-task joins that task.
    private func enqueue(_ text: String, _ start: Double = now(), also: String? = nil) {
        // A question is waiting. A spoken yes or no answers it; anything else means no, and is the next thing to do.
        if question != nil {
            let r = Talk.reply(text, room: open)
            Metrics.event("answered by voice: \(r)")
            reply(r == .yes)
            if r != .other { return }
        }
        fade?.cancel()
        if open { phase = .working; line = "Thinking" }
        guard job == nil else {
            // Held by exactly one owner at a time, so nothing said once can run twice.
            Task { if !(await agent.add(text)) { queue.append((text, start, also)); if job == nil { runQueue() } } }
            return
        }
        queue.append((text, start, also))
        runQueue()
    }
    private func runQueue() {
        result = ""
        job = Task {
            var current: (text: String, start: Double, also: String?)?
            do {
                while !queue.isEmpty {
                    let next = queue.removeFirst()
                    current = next
                    result = try await agent.run(next.text, from: next.start, also: next.also)
                    current = nil
                    // Talk that was not for us leaves no trace on screen.
                    if result.isEmpty { continue }
                    HistoryBook.shared.record(next.text, result, since: next.start, .worked)
                    try Task.checkCancellation()
                    page = await agent.page()
                }
                job = nil
                Metrics.event("done")
                if showHint { showHint = false; Settings.store.set(true, forKey: "used") }
                // Still talking: the result waits until you finish.
                if phase == .working, !finishing { if result.isEmpty { phase = open ? .listening : .idle } else { finish(result, .done) } }
                if Settings.speak { voice.speak(AVSpeechUtterance(string: result)) }
            } catch {
                if Task.isCancelled { if let c = current { HistoryBook.shared.record(c.text, "Stopped", since: c.start, .stopped) }; return }
                job = nil; queue = []
                if let c = current { HistoryBook.shared.record(c.text, Self.plain(error), since: c.start, .failed) }
                Metrics.event("request failed: \(Self.plain(error).prefix(200))")
                if phase != .listening { fail(Self.plain(error)) } else { trouble = Self.plain(error) }
            }
            Task { try? await Task.sleep(for: .seconds(60)); await agent.idle() }
        }
    }
    /// System errors describe themselves in code; people get the sentence inside.
    private static func plain(_ e: Error) -> String { e is ActionError || e is APIError ? "\(e)" : e.localizedDescription }
    private func fail(_ s: String) { finish(s, .failed); shakes += 1 }
    /// Shows the outcome long enough to read, then shrinks back.
    private func finish(_ s: String, _ p: Phase) {
        line = s; phase = p
        if p == .done, s.count > 12 { lastAnswer = s }
        fade?.cancel()
        fade = Task {
            try await Task.sleep(for: .seconds(s.hasSuffix("?") ? 20 : min(25, 1.8 + Double(s.count) * 0.06)))
            if phase == p { phase = open && listener != nil ? .listening : .idle }
        }
    }
    /// Wait for the microphone to finish opening, then close it, or a quick tap would leave it on.
    private func closeMic() {
        if let l = listener, let o = opening { listener = nil; Task { _ = try? await o.value; await l.cancel() } }
    }
    func endWatch() {
        guard watch != nil else { return }
        watch = nil
        Task { await agent.stopWatching() }
    }
    /// Ends listening without touching work in progress.
    private func dropMic() { closeMic(); level = 0; phase = job == nil ? .idle : .working }
    /// Ends the work, but not an open microphone.
    private func interrupt(_ why: String) {
        if phase == .working { Metrics.event("stopped: \(why)") }
        if guiding { guiding = false; ink.wipeLesson() }
        endWatch()
        voice.stopSpeaking(at: .immediate)
        job?.cancel(); job = nil; queue = []; finishing = false; stops += 1
        reply(false)
    }
    func stop(_ why: String = "stop pressed") {
        let busy = job != nil || phase == .working
        interrupt(why)
        if open, busy { finish("Stopped", .done); return }
        if open { closeOpen("Stopped listening"); return }
        silence?.cancel()
        closeMic()
        if busy { finish("Stopped", .done) } else if phase == .listening { phase = .idle }
    }
    /// The user always wins: a real click or key press stops the agent.
    func userTouched(_ e: NSEvent) {
        guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) != ownEventMark else { return }
        // The talk key plus another key is a normal shortcut, not a request to talk.
        if phase == .listening, holding, !open, e.type == .keyDown { holding = false; Metrics.event("talk cancelled by another key"); dropMic(); return }
        // Ignore the tail of a click on "Allow once".
        // Escape always ends it. During a lesson every other click and key is the user doing the step.
        let escape = e.type == .keyDown && e.keyCode == UInt16(kVK_Escape)
        // In the background the user goes on with their own work. Escape twice within a second ends ours.
        if hiding, phase == .working || phase == .listening {
            guard escape else { return }
            if now() - escaped > 1 { escaped = now(); return }
        }
        if escape { ink.clear(); endWatch(); Task { await agent.forgetDrawings() } }
        // Scrolling counts like moving the mouse: a real scroll takes over, a brush of the trackpad does not. The tail of an earlier flick does not count.
        var scrolled = false
        if e.type == .scrollWheel {
            guard e.momentumPhase.isEmpty, phase == .working || watch?.hasPrefix("Clicking") == true else { return }
            takeover.tolerance = Settings.tolerance
            scrolled = takeover.scrolls(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, lines: !e.hasPreciseScrollingDeltas, at: now())
            guard scrolled else { return }
        }
        // While it clicks targets by itself, touching the mouse or keyboard takes over.
        if watch?.hasPrefix("Clicking") == true, scrolled || e.type != .mouseMoved || hypot(e.deltaX, e.deltaY) > 25 { endWatch(); return }
        guard phase == .working, question == nil, now() - answeredAt > 0.7, escape || !guiding else { return }
        // Grabbing the mouse takes over too; a nudge of the desk does not.
        if e.type == .mouseMoved {
            takeover.tolerance = Settings.tolerance
            guard takeover.moves(dx: e.deltaX, dy: e.deltaY, at: now()) else { return }
        }
        stop("user took over (\(e.type == .keyDown ? "key" : e.type == .mouseMoved ? "mouse" : e.type == .scrollWheel ? "scroll" : "click"))")
        line = "Stopped, because you took over"
    }
}

struct SettingsView: View {
    var saved: () -> Void = {}
    @AppStorage("model", store: Settings.store) var model = Settings.models[0]
    @AppStorage("pageText", store: Settings.store) var pageText = true
    @AppStorage("private", store: Settings.store) var secret = ""
    @AppStorage("history", store: Settings.store) var history = false
    @AppStorage("notes", store: Settings.store) var notes = ""
    @AppStorage("mic", store: Settings.store) var mic = ""
    @AppStorage("effort", store: Settings.store) var effort = "low"
    @AppStorage("fast", store: Settings.store) var fast = false
    @AppStorage("speak", store: Settings.store) var speak = false
    @AppStorage("background", store: Settings.store) var background = false
    @AppStorage("onlyApp", store: Settings.store) var onlyApp = false
    @AppStorage("showOnly", store: Settings.store) var showOnly = false
    @AppStorage("language", store: Settings.store) var language = ""
    @AppStorage("updateDaily", store: Settings.store) var daily = false
    @State private var languages: [Locale] = []
    @State private var key = ""
    @State private var note = Settings.hasKey() ? "A key is saved." : "No key saved yet."
    var body: some View {
        Form {
            ProviderSettings(saved: saved)
            TextField("Always remember", text: $notes, prompt: Text("For example: use the Work profile in Chrome"), axis: .vertical).lineLimit(2...6)
            Picker("Microphone", selection: $mic) {
                Text("Automatic").tag("")
                ForEach(Mic.all()) { Text($0.name).tag($0.id) }
            }
            Picker("Thinking", selection: $effort) {
                Text("Fast").tag("low"); Text("Balanced").tag("medium"); Text("Smart (slower)").tag("high")
            }
            Toggle("Fast mode (Opus only, costs twice as much)", isOn: $fast)
            Toggle("Work in the background, so I can keep using the mouse", isOn: $background)
            Toggle("Show me only: point and explain, never click or type", isOn: $showOnly)
            Toggle("Show the AI only the app it works in", isOn: $onlyApp)
            Toggle("Speak replies", isOn: $speak)
            Picker("I speak", selection: $language) {
                Text("Same as this Mac").tag("")
                ForEach(languages, id: \.identifier) { l in Text(Locale.current.localizedString(forIdentifier: l.identifier) ?? l.identifier).tag(l.identifier) }
            }.task { languages = await SpeechTranscriber.supportedLocales.sorted { $0.identifier < $1.identifier } }
            Toggle("Open at login", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { note = "macOS refused: \(error.localizedDescription)" }
            }))
            Toggle("Let the AI read the text in front (faster than screenshots)", isOn: $pageText)
            TextField("Private apps and sites", text: $secret, prompt: Text("For example: 1Password, mybank.com"))
            Toggle("Keep a history on this Mac of my requests and what Slipstream saw and did, to help fix mistakes", isOn: $history)
            Toggle("Look for a new version once a day (asks GitHub, sends nothing about you)", isOn: $daily).disabled(!Updater.possible)
            ControlsSection()
            Text("Most AI requests send the AI you chose the titles of your open windows, the names of controls and, if allowed, the text in the window in front. Harder ones also send a screenshot of that display, sometimes before you finish speaking when the window is a camera, video or canvas. Nothing from private apps and sites is sent, unless their window is visible beside the one you are using. With always listening on, the words of everyone it hears are sent as text.")
                .font(.caption).foregroundStyle(.secondary)
        }.formStyle(.grouped).frame(width: 460, height: 680)
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// Our own clicks are never meant for our own buttons.
    override func sendEvent(_ e: NSEvent) {
        if [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp].contains(e.type), e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ownEventMark { Metrics.event("ignored our own click on the bar"); return }
        super.sendEvent(e)
    }
}
final class PillHost: NSHostingView<PillView> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var item: NSStatusItem!
    private var pointing = NSMenuItem()
    private lazy var updater = Updater { [model] in model.phase != .idle }
    private var panel: Panel!
    private var settings: NSWindow?
    private var hotKeys: [EventHotKeyRef] = []
    private var talk = Settings.talkKey
    private var monitors: [Any] = []
    private var trusted = false
    private var held: UInt16?
    /// Our own clicks are on their way, so nothing of ours may catch them.
    private var passing = false
    private var toldPlace = false
    /// The window is far larger than what shows. Everywhere but on the drop and the bar, clicks belong to whatever is behind.
    private func letThrough() {
        guard panel != nil else { return }
        let p = NSEvent.mouseLocation, f = panel.frame
        if !toldPlace, let o = model.areas.first, !o.isEmpty { toldPlace = true; Metrics.event("button at \(Int(f.minX + o.midX)),\(Int(f.maxY - o.midY)) from the bottom left") }
        let over = panel.isVisible && model.areas.contains { !$0.isEmpty && NSRect(x: f.minX + $0.minX, y: f.maxY - $0.maxY, width: $0.width, height: $0.height).contains(p) }
        if model.over != over { model.over = over }
        let through = passing || !over
        if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }
    }
    private var pressedAt = 0.0
    private var tappedAt = 0.0

    /// A second copy would fight the first for the microphone and the keys: bring the first forward and leave.
    private func refuseSecondCopy() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)
        switch SingleInstance.decide(me: me, running: others + [me], restartedFrom: SingleInstance.restartedFrom(CommandLine.arguments)) {
        case .go: return false
        case .waitThenGo(let old):
            let end = now() + 5
            while now() < end, NSRunningApplication(processIdentifier: old).map({ !$0.isTerminated }) == true { Thread.sleep(forTimeInterval: 0.05) }
            return false
        case .stand(let first):
            NSRunningApplication(processIdentifier: first)?.activate()
            Metrics.event("a second copy was started and quit")
            return true
        }
    }
    func applicationWillTerminate(_ n: Notification) {
        model.shutDown()
        updater.closing()
        hotKeys.forEach { UnregisterEventHotKey($0) }
        Metrics.flush()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        if refuseSecondCopy() { NSApp.terminate(nil); return }
        // Before anything that could fail in a new version.
        if updater.start() { return }
        Agreement.interactive = true
        Agreement.present = { Task { @MainActor in NoticeWindow.shared.showIfNeeded() } }
        if Disclosure.showAtLaunch(accepted: Agreement.ok ? Disclosure.version : Agreement.accepted, hasKey: Settings.hasKey(), usedBefore: Settings.store.bool(forKey: "used")) { NoticeWindow.shared.show() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        showIcon()
        let menu = NSMenu()
        for (t, s) in [("Show or Hide", #selector(toggle)), ("Copy Last Answer", #selector(copyAnswer)), ("History\u{2026}", #selector(openHistory)), ("Settings\u{2026}", #selector(openSettings)), ("Stop", #selector(stopNow))] {
            menu.addItem(withTitle: t, action: s, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        pointing = menu.addItem(withTitle: "Show Me Only", action: #selector(toggleShowOnly), keyEquivalent: ""); pointing.target = self
        pointing.toolTip = "Explains and points. Never clicks or types."
        pointing.state = Settings.showOnly ? .on : .off
        menu.addItem(.separator())
        updater.item.target = updater
        menu.addItem(updater.item)
        menu.addItem(withTitle: "Quit Slipstream", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.contentView = PillHost(rootView: PillView(m: model))
        place()
        panel.orderFrontRegardless()
        model.takeFocus = { [weak self] in self?.panel.makeKey() }
        // Give the keyboard back, or the agent would type into our own panel.
        model.releaseFocus = { [weak self] in self?.panel.orderOut(nil); self?.panel.orderFrontRegardless() }
        model.showBar = { [weak self] in self?.panel.orderFrontRegardless() }
        model.openSettings = { [weak self] in self?.openSettings() }
        model.letGo = { [weak self] in self?.held = nil }
        model.clickThrough = { [weak self] on in self?.passing = on; self?.letThrough() }
        model.placed = { [weak self] in DispatchQueue.main.async { self?.letThrough() } }
        panel.acceptsMouseMovedEvents = true
        letThrough()

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            if Quick.isBrowser(id) { Settings.store.set(id, forKey: "browser") }
        }
        registerHotKeys()
        trackIcon()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: Settings.store, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.keysChanged(); self?.pointing.state = Settings.showOnly ? .on : .off } }
        NotificationCenter.default.addObserver(forName: .recordingShortcut, object: nil, queue: .main) { [weak self] n in MainActor.assumeIsolated { self?.recording(n.object as? Bool ?? false) } }
        // Another keyboard layout puts the characters elsewhere.
        DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.model.layoutChanged() } }
        listen()
        if Settings.hasKey() { model.keySaved() } else { model.checkNeeds() }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        // Offline at launch, the download fails. It is tried again every half minute until it works.
        Task {
            for attempt in 0..<40 {
                do { try await Listener.install(); return } catch { Metrics.event("speech model download failed (try \(attempt + 1)): \(error.localizedDescription)") }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
    private func tick() {
        letThrough()
        model.checkNeeds()
        if AXIsProcessTrusted() != trusted { listen() }
        if model.phase == .idle, !model.typing { place() }
    }
    /// Top centre of whichever display the pointer is on.
    private func place() {
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main else { return }
        let p = NSPoint(x: (s.frame.midX - panel.frame.width / 2).rounded(), y: s.visibleFrame.maxY - panel.frame.height)
        if panel.frame.origin != p { panel.setFrameOrigin(p) }
    }
    /// Key events reach us only once Accessibility is allowed, so this runs again when that changes.
    private func listen() {
        trusted = AXIsProcessTrusted()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel]) { [weak self] e in
                MainActor.assumeIsolated { if e.type == .mouseMoved { self?.letThrough() }; self?.model.userTouched(e) }
            },
            NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in MainActor.assumeIsolated { self?.letThrough() }; return e },
            NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in MainActor.assumeIsolated { self?.modifier(e) } },
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in MainActor.assumeIsolated { self?.modifier(e) }; return e },
        ].compactMap { $0 }
    }
    private func modifier(_ e: NSEvent) {
        guard let bit = talk.flagBit(for: e.keyCode), e.cgEvent?.getIntegerValueField(.eventSourceUserData) != ownEventMark else { return }
        if e.modifierFlags.contains(NSEvent.ModifierFlags(rawValue: bit)) {
            guard held == nil else { return }
            held = e.keyCode
            // Open the microphone at once, or the first word is lost. A shortcut such as Command-C closes it again.
            pressedAt = e.timestamp
            if model.open { return }
            place(); model.holding = true; model.heldKey = e.keyCode; model.talkDown()
        } else if held == e.keyCode {
            held = nil
            let tap = e.timestamp - pressedAt < 0.25
            if model.open { if tap { model.toggleOpen() }; return }
            if tap, e.timestamp - tappedAt < 0.45 { tappedAt = 0; model.holding = false; model.toggleOpen(); return }
            if tap { tappedAt = e.timestamp }
            if model.holding { model.talkUp(); model.holding = false }
        }
    }
    private var handlerInstalled = false, appliedKeys = ""
    /// The backup shortcut and, if the user chose a combination to talk with, that one. Neither needs any permission.
    private func registerHotKeys() {
        hotKeys.forEach { UnregisterEventHotKey($0) }; hotKeys = []
        talk = Settings.talkKey
        appliedKeys = talk.stored + "|" + BackupKey.stored(Settings.backupKey)
        model.talkHint = talk.hint
        if !handlerInstalled {
            handlerInstalled = true
            var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                         EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            InstallEventHandler(GetApplicationEventTarget(), { _, e, p in
                let me = Unmanaged<AppDelegate>.fromOpaque(p!).takeUnretainedValue(), down = GetEventKind(e) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated { down ? me.model.talkDown() : me.model.talkUp() }
                return noErr
            }, 2, &specs, Unmanaged.passUnretained(self).toOpaque(), nil)
        }
        for (n, c) in [Settings.backupKey, talk.chord].enumerated() {
            guard let c, n == 1 || c != talk.chord else { continue }
            var ref: EventHotKeyRef?
            let r = RegisterEventHotKey(UInt32(c.keyCode), c.carbonModifiers, EventHotKeyID(signature: 0x534C4950, id: UInt32(n + 1)), GetApplicationEventTarget(), 0, &ref)
            if r == noErr, let ref { hotKeys.append(ref) } else { Metrics.event("shortcut \(c.display) could not be registered (\(r))") }
        }
    }
    /// Settings changed: apply new keys, and keep the bar's hint honest. Other settings change often, so nothing happens unless the keys did.
    private func keysChanged() {
        guard !recordingNow, appliedKeys != Settings.talkKey.stored + "|" + BackupKey.stored(Settings.backupKey) else { return }
        held = nil; model.holding = false
        registerHotKeys()
    }
    private var recordingNow = false
    /// While the user records a shortcut, ours must not fire.
    private func recording(_ on: Bool) {
        recordingNow = on
        if on { hotKeys.forEach { UnregisterEventHotKey($0) }; hotKeys = [] } else { registerHotKeys() }
    }
    private func showIcon() {
        let a = Activity(listening: model.phase == .listening, working: model.phase == .working)
        item.button?.image = NSImage(systemSymbolName: a.symbol, accessibilityDescription: a.label)
        item.button?.toolTip = a.label
    }
    /// The menu bar icon follows the app: idle, listening, working.
    private func trackIcon() {
        withObservationTracking { _ = model.phase } onChange: { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.showIcon(); self?.trackIcon() } } }
    }
    @objc func openHistory() {
        HistoryWindow.shared.show(runAgain: { [weak self] t in self?.model.rerun(t) }, openSettings: { [weak self] in self?.openSettings() })
    }
    @objc func toggle() { panel.isVisible ? panel.orderOut(nil) : panel.orderFrontRegardless() }
    @objc func stopNow() { model.stop() }
    @objc func toggleShowOnly() { Settings.store.set(!Settings.showOnly, forKey: "showOnly") }
    @objc func copyAnswer() {
        guard !model.lastAnswer.isEmpty else { NSSound.beep(); return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.lastAnswer, forType: .string)
    }
    @objc func openSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(saved: { [weak self] in self?.model.keySaved(); NoticeWindow.shared.showIfNeeded() })))
            w.title = "Slipstream Settings"; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }
}

/// Shows a sample lesson in an ordinary window, so the drawings can be checked without covering the screen.
@MainActor func inkGallery(_ file: String? = nil) {
    let m = InkModel()
    m.size = CGSize(width: 900, height: 560)
    m.marks = [Mark(id: 1, box: CGRect(x: 120, y: 14, width: 44, height: 20), label: "Open the File menu"),
               Mark(id: 2, box: CGRect(x: 40, y: 200, width: 36, height: 36), label: "Pick the crop tool"),
               Mark(id: 3, box: CGRect(x: 800, y: 480, width: 80, height: 30), label: "Then press Export when the picture looks right")]
    m.notes = [Note(id: "list", text: "Milk\nEggs\nBread", at: CGPoint(x: 420, y: 250)), Note(id: "score", text: "Ana 2   Ravi 1", at: CGPoint(x: 640, y: 120))]
    m.sketches = [try? Sketch(name: "c", kind: "circle", numbers: [700, 330, 60]), try? Sketch(name: "a", kind: "arrow", numbers: [520, 440, 640, 370]), try? Sketch(name: "p", kind: "path", numbers: [60, 420, 110, 380, 160, 430, 210, 380, 260, 430, 310, 390])].compactMap { $0 }
    m.card = "Cropping cuts away the edges. You can undo it any time with Command-Z."
    // A file of strokes, one JSON object per line, is shown exactly as the app would show it.
    if let file, let text = try? String(contentsOfFile: file, encoding: .utf8) {
        m.marks = []; m.card = nil; m.notes = []; m.sketches = []
        for l in text.split(separator: "\n") {
            // Pictures sit in a row, so several can be judged at once.
            if l.hasPrefix("picture ") {
                do {
                    guard case .picture(let n, let svg)? = try PlanLine.parse(String(l)), let i = NSImage(data: Data(svg.utf8)), i.isValid else { print("refused: not drawable"); continue }
                    let k = CGFloat(m.art.count)
                    m.art.append(Art(id: n + "\(k)", image: i, center: CGPoint(x: 120 + k.truncatingRemainder(dividingBy: 4) * 215, y: 150 + (k / 4).rounded(.down) * 250), width: 190))
                } catch { print("refused: \(error)") }
                continue
            }
            guard let o = (try? JSONSerialization.jsonObject(with: Data(l.utf8))) as? [String: Any], let n = o["numbers"] as? [NSNumber] else { continue }
            do { m.sketches.append(try Sketch(name: o["name"] as? String ?? "", kind: o["shape"] as? String ?? "", numbers: n.map(\.doubleValue))) } catch { print("refused: \(error)") }
        }
    }
    let w = NSWindow(contentRect: NSRect(x: 200, y: 160, width: 900, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
    w.title = "Slipstream drawings"
    w.contentView = NSHostingView(rootView: ZStack(alignment: .topLeading) {
        LinearGradient(colors: [.white, Color(red: 0.7, green: 0.77, blue: 0.86), Color(red: 0.16, green: 0.2, blue: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
        ForEach(m.marks) { k in RoundedRectangle(cornerRadius: 4).fill(.gray.opacity(0.5)).frame(width: k.box.width, height: k.box.height).position(x: k.box.midX, y: k.box.midY) }
        InkView(m: m)
    })
    w.orderBack(nil)
    print(w.windowNumber); fflush(stdout)
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
    withExtendedLifetime(w) { NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run() }
}

/// Shows every state in one real window for a few seconds, so glass and motion can be checked without using the app.
@MainActor func gallery() {
    func pill(_ f: (Model) -> Void) -> some View {
        let m = Model()
        m.showHint = true
        f(m)
        return PillView(m: m).frame(width: 400).fixedSize(horizontal: false, vertical: true)
    }
    let left = VStack(spacing: 16) {
        pill { $0.showHint = false }
        pill { _ in }
        pill { $0.phase = .listening; $0.level = 0.9; $0.wave = (0..<18).map { 0.5 + 0.45 * sin(Double($0) * 1.3) } }
        pill { $0.phase = .listening; $0.level = 0.4; $0.wave = (0..<18).map { 0.35 + 0.3 * sin(Double($0) * 0.9) }; $0.heard = "Open Safari and search for flights to Mumbai next Friday" }
        pill { $0.phase = .working; $0.line = "Open www.google.com" }
    }
    let right = VStack(spacing: 16) {
        pill { $0.phase = .done; $0.line = "Done." }
        pill { $0.phase = .failed; $0.line = "No app named Spotfy" }
        pill { $0.phase = .working; $0.question = "Click \"Send\"" }
        pill { $0.missing = [.accessibility, .screen] }
        pill { $0.typing = true }.disabled(true)
    }
    let back = LinearGradient(colors: [.white, Color(red: 0.72, green: 0.78, blue: 0.84), Color(red: 0.12, green: 0.15, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
    let w = NSWindow(contentRect: NSRect(x: 200, y: 100, width: 860, height: 720), styleMask: [.titled], backing: .buffered, defer: false)
    w.title = "Slipstream states"
    w.contentView = NSHostingView(rootView: HStack(alignment: .top, spacing: 0) { left; right }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(back))
    w.orderFrontRegardless()
    print(w.windowNumber); fflush(stdout)
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
    withExtendedLifetime(w) { NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run() }
}
