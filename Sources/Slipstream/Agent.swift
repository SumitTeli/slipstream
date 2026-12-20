import AppKit
import Foundation
import SlipstreamCore

protocol AgentUI: Sendable {
    func status(_ s: String) async
    func confirm(_ what: String) async -> Bool
    /// True while we post clicks, so they pass through our own window.
    func acting(_ on: Bool) async
    /// The task runs in the background: the user's own mouse and keyboard no longer mean "let me".
    func behind(_ on: Bool) async
    /// Shows where the next action lands. `press` draws the click.
    func point(_ p: CGPoint, press: Bool) async
    /// `waiting` means the user is expected to do the step, so their clicks must not stop the guide.
    func draw(_ marks: [Mark], _ card: String?, waiting: Bool) async
    func recolor(_ hex: String) async
    func wipe() async
    func write(_ name: String, _ text: String?, at: CGPoint?) async
    func resize(_ size: String) async
    /// False when nothing by that name is on screen.
    func place(_ name: String, _ spot: String) async -> Bool
    /// Moves something already on screen.
    func move(_ name: String, to: CGPoint) async
    func sketch(_ s: Sketch) async
    func picture(_ name: String, svg: String, at: CGPoint?, width: CGFloat) async -> Bool
    /// Nil when nothing is being watched any more.
    func watching(_ what: String?) async
    func say(_ s: String) async
    /// A watch hands a bigger job to the full step, as if the user had asked for it.
    func ask(_ request: String) async
}

/// The loop: look, ask Claude, act on each tool call as it streams in, look again.
actor Agent {
    /// Text typed since the last Return, per app, kept across requests.
    private var typedLines: [pid_t: TypedLine] = [:]
    let screen = Screen()
    private let hands: Hands
    private let claude = Claude()
    private let ui: AgentUI
    private let dryRun: Bool
    private var messages: [[String: Any]] = []
    private var images = 0
    /// The windows as they were in the picture the model is looking at.
    private var pictured: WindowStack?
    /// Something was done since that picture, so changes on screen are expected.
    private var touched = false
    private static func windows() -> WindowStack { WindowStack(rows: CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [], own: getpid()) }
    private var lastUsed = 0.0
    private var elements: [Element] = []
    private var firstActionFrom: Double?
    private var request = "" { didSet { unnamedOK = false } }
    /// One yes covers every press that cannot be read in the same request.
    private var unnamedOK = false
    private var seen = ElementSnapshot()
    private var hidden = false
    private var shown: [Mark] = []
    private var others: [OpenWindow] = []
    private var notes: [String: String] = [:]
    private var followers: [Follower] = []
    private var following: Task<Void, Never>?
    /// Where each note sits, in picture pixels. Our own drawings are not in the pictures, so the model has to be told.
    private var places: [String: CGPoint] = [:]
    private var heardWords = ""
    private var talkBefore: [String] = []
    private var talkAt = 0.0
    /// Only planning so far: nothing has been touched, so watching may go on.
    private var onlyThinking = false
    private var heardAt = 0.0
    /// When the newest watch was set. Words said before it are the request itself or older talk, not news for the watcher.
    private var watchSince = 0.0
    /// The microphone is open, so not everything said is meant for us.
    private var overheard = false
    private var rules: [Rule] = []
    private var watcher: Task<Void, Never>?
    private var doneLocally: [String] = []
    /// Reasons the safety rules gave for refusing a step, so a run that only ever gets refused can be stopped.
    private var denied: Set<String> = []
    private var conversing = false
    private var busy = false
    private var recent: [String] = []
    private var recentAt = 0.0
    /// When a watch last looked at the screen: words said soon after are most likely about it.
    private var watchedAt = 0.0
    /// Something of ours is on the screen: a note, a picture, or marks from a lesson.
    private var inkedAt = 0.0
    private var inked: Bool { !notes.isEmpty || inkedAt > 0 && now() - inkedAt < 900 }
    private var asked = false
    private var question: String?
    private struct Guess { let text: String, pid: pid_t?, at: Double, lines: AsyncThrowingStream<String, Error> }
    private var guess: Guess?
    /// A screenshot request already under way for words that will probably need one.
    private struct Glance { let text: String, pid: pid_t?, at: Double, message: [String: Any], reply: Task<AsyncThrowingStream<Data, Error>, Error> }
    private var glance: Glance?
    private func dropGlance() { glance?.reply.cancel(); glance = nil }
    private var inbox: [String] = []
    private var awake: Set<pid_t> = []
    static let halted = "Not executed: an earlier computer action in this turn failed."

    func setLayout(_ l: [String: KeySpot]) async { await hands.setLayout(l) }
    init(ui: AgentUI, layout: [String: KeySpot], dryRun: Bool = false) {
        self.ui = ui; self.dryRun = dryRun
        hands = Hands(layout: layout)
    }

    /// Called when the talk key goes down, so this work is done before the user finishes speaking.
    func prepare() async {
        claude.warm()
        if let a = Self.front, awake.insert(a.processIdentifier).inserted { AX.wake(a) }
        try? await screen.start()
    }
    /// Local commands run before screen capture has started, so fall back to the display's own size.
    private var map: ScreenMap {
        let d = CGDisplayBounds(Screen.activeDisplay())
        return screen.map ?? ScreenMap(image: ScreenMap.imageSize(for: d.size), display: d)
    }
    /// On quit: let go of the mouse button and any key held down.
    func releaseAll() async { await hands.release() }
    func idle() async { if !busy, watcher == nil, following == nil, now() - lastUsed > 55 { await screen.stop() } }

    func run(_ said: String, from start: Double, also: String? = nil) async throws -> String {
        alsoHeard = SecondEar.useful(also, besides: said)
        let (task, asked) = Quick.behind(said), hide = !Settings.showOnly && (asked || Settings.background)
        Work.begin(behind: hide)
        // While it only shows, the user's own clicks are the point of it and stop nothing.
        await ui.behind(hide || Settings.showOnly)
        defer { Work.end(); Task { await ui.behind(false) } }
        firstActionFrom = start; request = task; busy = true; onlyThinking = true; shown = []
        defer { lastUsed = now(); firstActionFrom = nil; busy = false; onlyThinking = false; dropGlance() }
        do {
            let quick = await local(task)
            Metrics.log("local_check", since: start)
            if let actions = quick {
                var said = "Done"
                for a in actions {
                    let sent = now()
                    let r = await execute(a)
                    // A scroll that moved nothing is not done: the pointer was over something that does not scroll.
                    if case .scroll = a, r.error == nil, !dryRun, !Work.behind, let p = CGEvent(source: nil)?.location, screen.watching(p) {
                        let until = now() + 1.5
                        while screen.lastChange <= sent, now() < until { try await Task.sleep(for: .milliseconds(20)) }
                        if screen.lastChange <= sent { throw ActionError("Scrolled, but nothing on screen moved. Point at what should scroll and say it again") }
                    }
                    if let e = r.error {
                        if e.hasPrefix("The user declined") { return "Okay, I won\u{2019}t" }
                        throw ActionError(e)
                    }
                    if let n = r.note, n != "OK" { said = n }
                }
                Metrics.event("handled without AI: \(actions.map { String(describing: $0).prefix { $0 != "(" } })")
                // Keeps "now open the first one" making sense to the model afterwards.
                doneLocally = (doneLocally + [task]).suffix(3)
                remember(task, said)
                return said
            }
            let (reply, so) = try await fastLane(task)
            // What was really opened or made, so "open that folder" has a path to go by.
            let things = so.filter { l in ["make_folder", "write_file", "open_file", "open_url", "open_app"].contains { l.hasPrefix($0 + " ") } }.joined(separator: "; ")
            if let reply { if !reply.isEmpty { remember(task, reply, things) }; return reply }
            if hidden { return "That app is set to private" }
            Metrics.event("needs a screenshot")
            try await screen.start(on: Screen.activeDisplay())
            // The fast lane may have just opened or pressed something: a picture of a page still loading costs a wasted turn.
            if so.contains(where: { l in ["open_url", "open_app", "press", "key", "window"].contains { l.hasPrefix($0 + " ") } }) {
                let t = now(); try await screen.settle(since: t, max: 0.8, least: 0.25); Metrics.log("settle_handoff", since: t)
            }
            let answer = try await converse(task, done: so)
            remember(task, answer)
            return answer
        } catch {
            await hands.release()
            messages = []; images = 0
            throw error
        }
    }

    /// Opens the named app while the user is still talking. Opening an app is harmless and easy to undo.
    func early(_ app: String) async {
        guard !dryRun, let url = Hands.find(app), Self.front?.bundleURL != url else { return }
        let t = now()
        _ = try? await hands.perform(.openApp(app), map: ScreenMap(image: .init(width: 1, height: 1), display: .init(x: 0, y: 0, width: 1, height: 1)), elements: [])
        Metrics.log("early_open", since: t)
    }

    private func remember(_ task: String, _ outcome: String, _ things: String = "") {
        // Stopped part way, it is not done: the next request must not build on a finish that never came.
        let outcome = Task.isCancelled ? "(stopped by the user before it finished)" : outcome
        let front = Self.front
        let at = hidden || Settings.isPrivate(app: front?.localizedName, page: page(), browser: Quick.isBrowser(front?.bundleIdentifier)) ? "" : front.flatMap { f in Quick.isBrowser(f.bundleIdentifier) ? AX.place(f).map { " (page \($0) in \(f.localizedName ?? "the browser"))" } : nil } ?? ""
        let task = Secrets.scrub(String(task.prefix(900)))
        recent = (recent + ["- \"\(task)\" -> \(outcome.prefix(120))\(things.isEmpty ? "" : " [\(things.prefix(240))]")\(at)"]).suffix(5)
        recentAt = now()
        asked = outcome.hasSuffix("?")
        question = asked ? String(outcome.prefix(120)) : nil
        Metrics.history("\(task) -> \(outcome)")
    }

    /// Starts planning on what has been said so far. If those turn out to be the final words, the plan is already there.
    func speculate(_ text: String, also: String? = nil) async {
        // Never while working: it would renumber the controls the running task refers to.
        guard !busy, !dryRun, Agreement.ok, guess.map({ !PlanLine.same($0.text, text) }) ?? true, let key = Settings.apiKey() else { return }
        alsoHeard = SecondEar.useful(also, besides: text)
        guess = await ask(text, key)
        // A window with hardly any readable text, such as a camera, video or canvas, nearly always needs eyes.
        // Elsewhere the picture is taken only once it proves necessary, so most screens are never sent.
        guard !busy, !hidden, seen.entries.count < 15, glance.map({ !PlanLine.same($0.text, text) }) ?? true else { return }
        dropGlance()
        try? await screen.start()
        guard !busy, let saw = try? await observe() else { return }
        let message: [String: Any] = ["role": "user", "content": [["type": "text", "text": text + secondHearing + earlier]] + saw]
        let before = fresh() ? messages : []
        let claude = claude
        glance = Glance(text: text, pid: Self.front?.processIdentifier, at: now(), message: message, reply: Task { try await claude.stream(before + [message], key: key) })
    }
    /// Returns once the window has changed and then held still, instead of after a fixed time.
    private func ready(from before: Int, most: Double) async {
        let start = now()
        var last = before, steady = 0
        while now() - start < most, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(70))
            _ = await readElements(limit: 220, budget: 0.2)
            let f = seen.fingerprint
            steady = f == last ? steady + 1 : 0
            last = f
            // Changed and steady, or nothing happened for long enough that nothing will.
            if steady >= 2, f != before || now() - start > min(0.9, most) { break }
        }
        Metrics.log("page_ready", since: start)
    }
    private func ask(_ text: String, _ key: String, done: [String] = [], had: Set<String>? = nil) async -> Guess {
        let began = now()
        // A page's own links come after the browser's buttons, so read further than the screenshot lane does.
        _ = await readElements(limit: 220, budget: 0.2)
        let front = Self.front
        // A browser shares its page a moment after the first request. Planning on an empty page means guessing.
        if Quick.isBrowser(front?.bundleIdentifier) {
            let end = now() + 1.5
            while !seen.pageRead, now() < end {
                try? await Task.sleep(for: .milliseconds(60))
                _ = await readElements(limit: 220, budget: 0.2)
            }
        }
        hidden = Settings.isPrivate(app: front?.localizedName, page: seen.page ?? front.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.page($0) : nil }, browser: Quick.isBrowser(front?.bundleIdentifier))
        if hidden { seen = ElementSnapshot(app: "a private app"); elements = [] }
        if now() - recentAt > 900 { recent = []; asked = false }
        others = AX.otherWindows(front: front?.processIdentifier)
        let prompt = Planner.context(app: hidden ? "a private app, contents hidden" : front?.localizedName ?? "none", snapshot: seen, recent: recent + (notes.isEmpty ? [] : ["(written on screen now: " + notes.map { "\($0.key) = \($0.value)" }.joined(separator: "; ") + ")"]), page: hidden ? nil : front.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.place($0) : nil }, others: others, notes: hidden ? "" : AppNotes.text(for: front?.bundleIdentifier, appName: front?.localizedName), overheard: overheard && done.isEmpty && !Talk.soundsLikeCommand(text) && now() - watchedAt > 60, talk: now() - talkAt < 45 ? talkBefore : [], rules: rules.map(\.summary), question: now() - recentAt < 45 ? question : nil, since: now() - recentAt < 45 ? Int(now() - recentAt) : nil, screen: AX.frontScreen(front?.processIdentifier)) + "\nrequest: " + text + (done.isEmpty ? secondHearing : "")
            + (done.isEmpty ? "" : "\nalready done, continue from here: " + done.joined(separator: "; ")) + news(had)
        Metrics.log("read_page", since: began)
        return Guess(text: text, pid: front?.processIdentifier, at: now(), lines: claude.plan(prompt, key: key, hurry: done.isEmpty))
    }

    private var names: Set<String> { Set(seen.items.map { "\($0.role) \($0.label)" }) }
    /// A press that only opened a list or menu is a step on the way, not the thing that was asked.
    private func openedSomething(_ had: Set<String>) -> Bool {
        let new = names.subtracting(had).count
        return new >= 3 && new <= 60 && had.isSubset(of: names)
    }
    /// What the last step brought up, such as an opened list. Pointed out, or the same button gets pressed again.
    private func news(_ had: Set<String>?) -> String {
        guard let had, !hidden else { return "" }
        let new = seen.items.filter { !$0.label.isEmpty && !had.contains("\($0.role) \($0.label)") }
        // A whole new page is not news about one step.
        guard !new.isEmpty, new.count <= 40, new.count < seen.items.count else { return "" }
        return "\nthat step just brought up: " + new.prefix(40).map { "\($0.id) \"\($0.label.prefix(60).replacingOccurrences(of: "\n", with: " "))\"" }.joined(separator: ", ")
    }
    /// Acts from words and control names alone. Returns a reply when finished, or what it did so far when the screen must be seen.
    private func fastLane(_ task: String) async throws -> (String?, [String]) {
        guard let key = Settings.apiKey() else { throw ActionError(Settings.needKeyMessage) }
        try await Agreement.ensure()
        await ui.status("Thinking")
        let began = now(), pid = Self.front?.processIdentifier
        var plan: Guess
        if let g = guess, PlanLine.same(g.text, task), g.pid == pid, now() - g.at < 6 { plan = g; Metrics.event("plan was ready early") } else { plan = await ask(task, key) }
        guess = nil
        var did: [String] = [], first = true, failed = false, steps = 0, repairs = 0, kinds: [String] = []
        /// Watches set by this plan. If the plan goes on to act after one, it was a step of the job now, not an event to come: left running it would do the job twice.
        var setHere: [Rule] = []
        defer { Metrics.event("plan: \(kinds.joined(separator: ","))") }
        var round = 0, lessons = 0, confirmed = false
        /// Return after typing into a message box sends it. Held until it is clear that this is not the end of the message.
        var sending = false, unsent = false, remark: String?, pointless = false
        while round < 6 {
            round += 1
            let before = seen.fingerprint, was = look(), had = names
            var last: Action?, doubt = false
            var marks: [Mark] = [], card: String?, held: [(name: String, text: String, raw: String)] = []
            var more = false
            do {
                reading: for try await raw in plan.lines {
                    try Task.checkCancellation()
                    guard let line = try PlanLine.parse(raw) else { continue }
                    if first { first = false; Metrics.log("plan_first_line", since: began) }
                    kinds.append(String(raw.split(separator: " ").first ?? ""))
                    if sending {
                        sending = false
                        if case .action(.type) = line { _ = await execute(.key("Return", times: 1)) } else {
                            unsent = true; did.append("(typed but not sent, since the user did not say to send it)"); Metrics.event("kept a message from being sent unasked")
                        }
                    }
                    if line != .look, !held.isEmpty { if case .write = line {} else {
                        for h in held { notes[h.name] = h.text; await ui.write(h.name, h.text, at: nil); did.append(h.raw) }
                        held = []
                    } }
                    if line.needsFreshLook, let last, PlanLine.moves(last) { more = true; break reading }
                    switch line {
                    case .look: return (nil, did)
                    case .done(let s):
                        if pointless, !inked { Metrics.event("nothing of ours to change, so it is about the page"); return (nil, did) }
                        if unsent { return ("Typed, not sent", did) }
                        if let remark { return (remark, did) }
                        // "Not on this page" after reading only the top of it is no answer. The next step reads all of it.
                        if did.isEmpty, !overheard || question == nil, PlanLine.comesUpEmpty(s), PlanLine.asksSomething(task) { Metrics.event("no answer yet, looking further"); return (nil, did) }
                        // With no new step, the model has just looked at the result itself.
                        guard let last, let wrong = await doubts(about: last, was: was) else {
                            // After finding its way through several screens, it said so before seeing the last one. Look once before claiming it.
                            if round > 1 || PlanLine.severalParts(task, steps: did.count) || openedSomething(had), repairs == 0, !confirmed, let last, PlanLine.needsProof(last) {
                                confirmed = true; doubt = true; more = true
                                did.append(Self.partByPart)
                                break reading
                            }
                            return (s.isEmpty ? "Done" : s, did)
                        }
                        Metrics.event("check failed, trying again")
                        guard repairs < 2 else { return ("I tried, but it doesn\u{2019}t seem to have worked", did) }
                        repairs += 1; doubt = true; more = true
                        did.append("(check: \(wrong))")
                        break reading
                    case .next: more = true
                    case .ignore:
                        guard did.isEmpty else { return ("Done", did) }
                        // Kept for half a minute or so: the next sentence may turn it into a request.
                        talkBefore = (talkBefore + [String(task.prefix(160))]).suffix(4); talkAt = now()
                        Metrics.event("took it as talk")
                        Metrics.history("\(task) -> (taken as talk, ignored)")
                        return ("", did)
                    case .write(_, let t) where Risk.asksForSecret(t), .explain(let t) where Risk.asksForSecret(t), .show(_, let t) where Risk.asksForSecret(t):
                        Metrics.event("refused to ask for a secret on screen")
                    case .clear: await ui.wipe(); inkedAt = 0; notes = [:]; did.append(raw)
                    // Held back until the plan is known: if it goes on to look, the text belongs on something in view.
                    case .write(let n, let t): held.append((n, t, raw))
                    case .erase(let n): notes[n] = nil; await ui.write(n, nil, at: nil); did.append(raw)
                    case .size(let s): if inked { await ui.resize(s); did.append(raw) } else { pointless = true }
                    case .place(let n, let w): if await ui.place(n, w) { did.append(raw) } else { did.append("(nothing called \(n) is on screen)") }
                    case .picture(let n, let svg):
                        guard await ui.picture(n, svg: svg, at: nil, width: 340) else { throw ActionError("macOS could not draw that picture") }
                        Metrics.event("drew a picture, \(svg.utf8.count) bytes")
                        notes[n] = "a picture"; did.append("drew picture \(n)")
                    case .rule(let r):
                        if Settings.showOnly, !ShowOnly.allows(r) { throw ActionError(ShowOnly.refusal) }
                        addRule(r); setHere.append(r); did.append(raw)
                    // Its colour has to be seen once; after that the Mac follows it alone.
                    case .chase: return (nil, did + ["(the user wants a moving target clicked each time: find its color and start click_color now)"])
                    case .color(let c): await ui.recolor(c); if inked { did.append(raw) } else { pointless = true }
                    case .explain(let t): inkedAt = now(); card = t; did.append(raw); await ui.draw(marks, card, waiting: false)
                    case .show(let id, let label):
                        guard let e = elements.first(where: { $0.id == id }), !marks.contains(where: { $0.box == e.frame }) else { continue }
                        inkedAt = now()
                        marks.append(Mark(id: marks.count + 1 + round * 100, box: e.frame, label: label))
                        did.append("showed: \(label)")
                        await ui.draw(marks, card, waiting: false)
                    case .remember(let fact):
                        guard PlanLine.mayRemember(task, afterQuestion: asked) else { continue }
                        let here = Self.front.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.place($0) : nil } ?? ""
                        guard PlanLine.grounded(fact, in: task + " " + here) else { Metrics.event("refused to remember an invented detail"); return (nil, did) }
                        Settings.remember(fact)
                        Metrics.event("remembered something")
                    case .window, .action:
                        let a: Action
                        switch line {
                        case .window(let n):
                            guard others.indices.contains(n - 1) else { continue }
                            let w = others[n - 1]
                            a = .raise(pid: w.pid, app: w.app, title: w.title)
                        case .action(let x):
                            a = x
                            if !setHere.isEmpty {
                                rules.removeAll { setHere.contains($0) }; setHere = []
                                Metrics.event("dropped a watch the plan went on to do itself")
                                await ui.watching(rules.last?.summary)
                            }
                        default: continue
                        }
                        let front = Self.front
                        let placed = Work.behind ? a : Quick.place(a, frontApp: front?.bundleIdentifier, page: front.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.page($0) : nil })
                        if case .key(let k, _) = a, case .type? = last, let c = try? Keys.parse(k), Keys.submits(c), !PlanLine.mentionsSending(request + " " + (question == nil ? "" : recent.last ?? "")),
                           let here = Self.front, Gate.returnSends(host: Quick.isBrowser(here.bundleIdentifier) ? AX.page(here) : nil, app: here.bundleIdentifier), AX.inMessageBox(here.processIdentifier) { sending = true; continue }
                        // Numbers change with every look, so the story of what was done needs the names.
                        var told = Self.brief(raw)
                        if case .pressElement(let id) = placed, let e = elements.first(where: { $0.id == id }) { told = "pressed \"\(e.label.prefix(60))\""; Metrics.history("press: \(e.label.prefix(60))") }
                        // Words typed with no field chosen go nowhere, or worse, work as shortcuts. With one obvious field, choose it.
                        if case .type = placed, !dryRun, let pid = Self.front?.processIdentifier, !AX.inTextField(pid) {
                            let fields = elements.filter { AX.textRoles.contains($0.role) }, areas = fields.filter { $0.role == "AXTextArea" }
                            if let only = areas.count == 1 ? areas.first : fields.count == 1 ? fields.first : nil { _ = await execute(.pressElement(only.id)) }
                        }
                        let r = await execute(placed)
                        if let e = r.error {
                            if e.hasPrefix("The user declined") { throw Declined() }
                            did.append("\(told) (failed: \(e))")
                            // The rest of this plan assumed that step worked. Plan again once; after that, look at the screen.
                            guard !failed else { return (nil, did) }
                            failed = true; more = true
                            break reading
                        }
                        did.append(told)
                        // The selection was read back, and a shortcut on it, such as bold, shows nowhere in the text. Doing it twice would undo it.
                        if case .select? = last, case .key(let k, _) = placed, let c = try? Keys.parse(k), c.flags.contains(.maskCommand), !Keys.submits(c) {} else { last = placed }
                        if let n = r.note, n.hasSuffix("shows no window") { remark = n }
                    }
                }
            } catch is Declined { return ("Okay, I won\u{2019}t", did)
            } catch {
                try Task.checkCancellation()
                // The full agent can still do it, and knows what already happened.
                Metrics.event("fast lane gave up: \(type(of: error))")
                return (nil, did)
            }
            if sending { sending = false; Metrics.event("kept a message from being sent unasked"); return ("Typed, not sent", did) }
            for h in held { notes[h.name] = h.text; await ui.write(h.name, h.text, at: nil); did.append(h.raw) }
            if pointless, !inked { return (nil, did) }
            // The script simply ended after its steps: treat that as done, with the same check.
            if !more, !did.isEmpty, !dryRun {
                if let last, await doubts(about: last, was: was) != nil { return (nil, did) }
                if let last, !confirmed, repairs == 0, PlanLine.severalParts(task, steps: did.count), PlanLine.needsProof(last) {
                    confirmed = true; did.append(Self.partByPart)
                    plan = await ask(task, key, done: did, had: had)
                    continue
                }
                return ("Done", did)
            }
            // No progress twice in a row means text alone is not enough.
            guard more, round < 6, did.count > steps, !dryRun else { return (nil, did) }
            steps = did.count
            if !marks.isEmpty {
                // A lesson: wait for the user to do it, then show what comes next.
                await ui.draw(marks, card, waiting: true)
                guard await userStep(from: before) else { await ui.wipe(); return ("Ask again when you are ready", did) }
                await ui.wipe()
                did.append("(the user did that)")
                round = max(1, round - 1)
                lessons += 1
                if lessons > 15 { return ("That is a long one. Ask for the next part", did) }
                plan = await ask(task, key, done: did)
                continue
            }
            Metrics.event("fast lane step \(round + 1)")
            if !doubt { await ready(from: before, most: 3) }
            try Task.checkCancellation()
            plan = await ask(task, key, done: did, had: had)
        }
        return (nil, did)
    }
    private struct Declined: Error {}
    private static let partByPart = "(check: go through every part of the request, one by one, against what is now in front. All there: just done. A part missing: do it now. Cannot be told from the text, such as a drawing: look)"
    /// What a written file says would bury the rest of the story.
    private static func brief(_ raw: String) -> String { raw.hasPrefix("write_file ") ? raw.prefix { $0 != "|" }.trimmingCharacters(in: .whitespaces) : raw }

    // MARK: Things that stay attached

    /// `region` is the thing it belongs to, x0 y0 x1 y1 in picture pixels.
    private func follow(_ name: String, _ region: Any?, label: CGPoint) {
        followers.removeAll { $0.name == name }
        guard let a = (region as? [NSNumber])?.map(\.doubleValue), a.count == 4, a[2] - a[0] > 8, a[3] - a[1] > 8 else { return }
        followers.append(Follower(name: name, thing: CGRect(x: a[0], y: a[1], width: a[2] - a[0], height: a[3] - a[1]), label: label, picture: map.image))
        Metrics.event("attached something")
        if following == nil { following = Task { await self.followAlong() } }
    }
    private func followAlong() async {
        defer { following = nil }
        let start = now()
        var at: [String: CGPoint] = [:], last = 0.0
        try? await screen.start()
        try? await screen.eachFrame { pb in
            // Erased, replaced, or gone from view: let go.
            followers.removeAll { notes[$0.name] == nil || $0.lost > 90 }
            if followers.isEmpty || now() - start > 1800 { return false }
            guard now() - last > 0.045 else { return true }
            last = now()
            for f in followers {
                guard let p = f.next(pb), let s = try? map.toScreen(p) else { continue }
                places[f.name] = p
                // Ignore trembling, so a still head has a still label.
                if let o = at[f.name], hypot(o.x - s.x, o.y - s.y) < 3 { continue }
                at[f.name] = s
                await ui.move(f.name, to: s)
            }
            return true
        }
    }

    // MARK: Standing instructions

    /// What the user actually said about the watch running now, oldest first. The instruction is a model's summary of it,
    /// and summaries narrow: "win the game" becomes "guess when others draw". The judge gets both.
    private var watchWords: [String] = []
    /// Set when a watch starts from nothing, so it does not inherit the memory of an unrelated earlier one.
    private var freshWatch = false
    private func addRule(_ r: Rule) {
        guard !rules.contains(r), !Settings.showOnly || ShowOnly.allows(r) else { return }
        // One judging watch at a time: a new one is the same task told again, better, so it replaces the old.
        if case .judge = r {
            let had = rules.contains { if case .judge = $0 { return true }; return false }
            rules.removeAll { if case .judge = $0 { return true }; return false }
            if !had { watchWords = []; freshWatch = true }
            let said = request.trimmingCharacters(in: .whitespacesAndNewlines)
            if !said.isEmpty, watchWords.last != said { watchWords = Array((watchWords + [String(said.prefix(200))]).suffix(4)) }
        }
        rules = (rules + [r]).suffix(4); watchSince = now()
        Metrics.event("watching \(rules.count)")
        if watcher == nil { watcher = Task { await self.watch() } }
    }
    /// Words from an open microphone, for rules that depend on timing.
    func hear(_ words: String) { heardWords = String(words.suffix(120)); heardAt = now() }
    /// The same words as a second recogniser wrote them down.
    private var alsoHeard: String?
    private var secondHearing: String { alsoHeard.map { "\nthe same words, as another recogniser heard them: " + $0 } ?? "" }
    /// Names the user may say: what is on the screen, open windows and apps, and what was talked about. They stay on this Mac.
    func names() async -> [String] {
        if !busy { _ = await readElements(limit: 160, budget: 0.15) }
        let windows = AX.otherWindows(front: Self.front?.processIdentifier)
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName)
        // Capitalised words of earlier requests and notes are mostly names.
        let talked = (recent.joined(separator: " ") + " " + Settings.notes).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.first?.isUppercase == true }
        return SecondEar.names([apps, windows.map(\.app), seen.items.map(\.label), talked, windows.map(\.title), [seen.title]])
    }
    /// The user wiped the screen: nothing drawn is there any more.
    func forgetDrawings() { inkedAt = 0; notes = [:]; places = [:]; followers = [] }
    func setOverheard(_ on: Bool) { overheard = on; guess = nil }
    func stopWatching() { watcher?.cancel(); watcher = nil; rules = [] }
    var isWatching: Bool { watcher != nil }

    private func watch() async {
        let start = now()
        var edges: [String: Edge] = [:], looked = 0.0, acted = 0.0, looks = 0, idle = 0, moments: [String: Moment] = [:], lastShown: [String] = [], home: pid_t?, homeSite: String?, homeAt = 0.0, left = 0.0, read = 0.0, pressed: (r: Int, g: Int, b: Int)?
        await ui.watching(rules.last?.summary)
        defer { watcher = nil; rules = [] }
        // Half an hour, or 600 paid looks, whichever comes first.
        while !Task.isCancelled, !rules.isEmpty, now() - start < 1800, looks < 600 {
            try? await Task.sleep(for: .milliseconds(120))
            if busy, !onlyThinking { continue }
            // It watches the window it was asked about and nothing else. Elsewhere it waits, then gives up.
            let front = Self.front?.processIdentifier, site = page()
            // A watch set since belongs to the window in front now, not to the one an older watch was about.
            if home == nil || watchSince > homeAt { home = front; homeSite = site; homeAt = now(); left = 0 }
            // In a browser the watch belongs to the site, so opening another site does not hand it the old job.
            let elsewhere = front != home || (homeSite?.isEmpty == false && site?.isEmpty == false && !Quick.sameSite(site, homeSite))
            if elsewhere {
                if left == 0 { left = now(); Metrics.event("watching paused: another app or site is in front") }
                if now() - left > 120 { await ui.say("Stopped watching, since you moved on"); break }
                continue
            }
            left = 0
            for rule in rules {
                if Task.isCancelled { break }
                // Looking is safe while a sentence is being thought about; reading controls would renumber them.
                if busy { guard onlyThinking, case .judge = rule else { continue } }
                switch rule {
                case .appears(let text, let say):
                    guard now() - read > 0.4 else { continue }
                    read = now()
                    _ = await readElements(limit: 220, budget: 0.2)
                    if busy { break }
                    let want = text.lowercased()
                    let hit = seen.items.first { Target.names($0.label, want) }
                    let there = hit != nil || seen.entries.contains { if case .text(let t) = $0 { return Target.names(t, want) }; return false }
                    var e = edges[text] ?? Edge()
                    let fires = e.rises(there)
                    edges[text] = e
                    guard fires else { continue }
                    Metrics.event("a watched thing appeared")
                    if let say { await ui.say(say); rules.removeAll { $0 == rule } } else if let hit { request = "press \(text)"; _ = await execute(.pressElement(hit.id)) }
                case .judge(let what):
                    try? await screen.start()
                    // Only pay for a look when something moved, and at most about once a second.
                    // New words in the room are worth a look at once: they often mark the moment that matters.
                    let words = heardAt > max(looked, watchSince) ? heardWords : ""
                    // Each careful look that found nothing to do waits longer for the next (1, 2, then 4 s): a ticking clock is not news.
                    let gap = now() - heardAt < 6 || now() - acted < 3 ? 0.35 : min(4, 0.9 * pow(2, Double(min(idle, 3))))
                    guard !words.isEmpty || (screen.lastChange > looked || Self.shake) && now() - looked > gap, Agreement.ok, let key = Settings.apiKey(), !Settings.isPrivate(app: Self.front?.localizedName, page: page(), browser: Quick.isBrowser(Self.front?.bundleIdentifier)), let shot = try? screen.jpeg() else { continue }
                    looked = now(); looks += 1; watchedAt = looked
                    if freshWatch { freshWatch = false; moments["judge"] = nil; lastShown = [] }
                    var m = moments["judge"] ?? Moment()
                    defer { moments["judge"] = m }
                    let noted = notes.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
                    // While things are happening, decide and glance at the same time; a glance of no throws the decision away.
                    let lively = !m.isDone && (m.ongoing || now() - heardAt < 6 || now() - acted < 3)
                    // Small words in a picture blur: hints, scores and chat go along as text, read from the window itself.
                    _ = await readElements(limit: 220, budget: 0.15)
                    let shown = screenText()
                    // A page keeps its history in view; the judge must tell what just happened from what is old.
                    let pageLines = shown.components(separatedBy: " | ")
                    var seenBefore = Dictionary(lastShown.map { ($0, 1) }, uniquingKeysWith: +)
                    let fresh = pageLines.filter { l in if let n = seenBefore[l], n > 0 { seenBefore[l] = n - 1; return false }; return true }
                    let news = lastShown.isEmpty ? "" : String(fresh.joined(separator: " | ").suffix(800))
                    lastShown = pageLines
                    let goal = watchWords.joined(separator: " / then: ")
                    let deciding = lively ? Task { [claude, labels] in try await claude.judge(what, said: goal, notes: noted, labels: labels, earlier: m.earlier, heard: words, text: shown, news: news, picture: shot, key: key) } : nil
                    defer { deciding?.cancel() }
                    // Something that goes on (a game, a chat) needs no glance to say it is still there: straight to the careful look.
                    let glance: (view: String, yes: Bool)
                    if m.ongoing {
                        glance = ("still going, look \(looks)", true)
                    } else {
                        guard let g = try? await claude.spot(what, heard: words, picture: shot, key: key) else { continue }
                        glance = g
                        Metrics.log("watch_look", since: looked)
                        if busy && !onlyThinking || Task.isCancelled { break }
                        Metrics.history("look\(words.isEmpty ? "" : " after hearing \"\(words)\""): \(glance.view) | \(glance.yes ? "yes" : "no")")
                    }
                    // Once it is over, whatever comes next is a new event. Until then, the same one is never handled twice.
                    guard glance.yes else { m.over(); continue }
                    guard m.worthChecking(glance.view, at: now()) else { continue }
                    let decided: [String]?
                    if let deciding { decided = try? await deciding.value } else { decided = try? await claude.judge(what, said: goal, notes: noted, labels: labels, earlier: m.earlier, heard: words, text: shown, news: news, picture: shot, key: key) }
                    guard let lines = decided else { continue }
                    Metrics.log("watch_decide", since: looked)
                    if busy && !onlyThinking || Task.isCancelled { break }
                    Replay.keep(.init(instruction: what, said: goal, news: news, notes: noted, labels: labels, heard: words, text: shown, earlier: m.earlier, decided: lines), picture: shot)
                    Metrics.event("checked carefully: \(lines.compactMap { $0.split(separator: " ").first.map(String.init) }.joined(separator: ","))")
                    Metrics.history("decided: \(lines.joined(separator: " / ").prefix(300))")
                    if !busy { request = what }
                    var entry: [String] = []
                    let before = notes
                    if lines.contains(where: { $0 == "save" || $0.hasPrefix("save ") }), Self.keep(shot) { entry.append("saved a photo"); acted = now(); Metrics.event("saved a photo"); await ui.say("Photo saved") }
                    for l in lines {
                        guard await carryOut(l) else {
                            // The next look must know what did not work, or it tries the same again.
                            if let v = l.split(separator: " ").first, ["press", "type", "key", "stroke"].contains(String(v)) { entry.append("tried \(l.prefix(80)) but it failed") }
                            continue
                        }
                        // Writing a note again unchanged is not doing something.
                        if l.hasPrefix("write "), notes == before { continue }
                        entry.append(l); acted = now()
                    }
                    let seenNow = lines.first { $0.lowercased().hasPrefix("see") }.map { String($0.dropFirst(3).drop { $0 == ":" || $0 == " " }.prefix(80)) } ?? glance.view
                    let what = entry.isEmpty ? nil : seenNow + ", then " + entry.joined(separator: ", ")
                    if lines.contains("again") { m.goesOn(what) } else if let what { m.dealtWith(what, at: now()) }
                    idle = entry.isEmpty && words.isEmpty ? idle + 1 : 0
                    // Clicking one colour again and again needs no more judgment: let the Mac take over at full speed.
                    if let l = lines.first(where: { $0.hasPrefix("press ") }), lines.filter({ !$0.hasPrefix("see") }).count == 1 {
                        let n = l.split(separator: " ").compactMap { Double($0) }
                        let c = n.count == 2 ? Self.color(in: shot, at: CGPoint(x: n[0], y: n[1])) : nil
                        if let c, let p = pressed, Target.close(c, p) {
                            Metrics.event("taking over the clicking")
                            rules.removeAll { $0 == rule }
                            let next = Rule.chase(hex: String(format: "#%02x%02x%02x", c.r, c.g, c.b))
                            rules.append(next)
                            // The bar must say so: touching the mouse stops clicking, and goes by what it says.
                            await ui.watching(next.summary)
                        }
                        pressed = c
                    }
                    if lines.contains("stop") { rules.removeAll { $0 == rule } }
                case .chase(let hex):
                    await chase(hex)
                    rules.removeAll { $0 == rule }
                }
            }
        }
        await ui.watching(nil)
    }
    /// The words in the window in front, in reading order, without secrets. Empty when reading page text is off.
    private func screenText(limit: Int = 3000) -> String {
        guard Settings.pageText else { return "" }
        // A web page is read whole, without the browser's own menus and buttons: scores, hints and chat are all there.
        if let app = Self.front, Quick.isBrowser(app.bundleIdentifier) {
            let lines = AX.text(app, budget: 0.3).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !lines.isEmpty {
                let all = Secrets.scrub(lines.joined(separator: " | "))
                // The newest lines of a chat or feed are at the end, so a long page keeps its top and its end.
                return all.count <= limit ? all : String(all.prefix(limit / 4)) + " | ... | " + String(all.suffix(limit * 3 / 4))
            }
        }
        var out: [String] = [], last = ""
        for entry in seen.entries {
            let t: String
            switch entry {
            case .control(let i): t = [seen.items[i].label, seen.state[i] ?? ""].filter { !$0.isEmpty }.joined(separator: " = ")
            case .text(let x): t = x
            }
            let c = t.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            guard !c.isEmpty, c != last else { continue }
            out.append(c); last = c
        }
        return String(Secrets.scrub(out.joined(separator: " | ")).prefix(limit))
    }
    /// The colour at a point of a picture already taken, so a target that has since moved does not matter.
    /// An error without its quoted parts, which can hold what was typed or seen, for the local log.
    static func unquoted(_ e: String) -> String {
        String(e.replacing(#/["\u{201C}][^"\u{201D}]*["\u{201D}]/#, with: "\u{2026}").prefix(100))
    }
    private static func color(in jpeg: Data, at p: CGPoint) -> (r: Int, g: Int, b: Int)? {
        guard let rep = NSBitmapImageRep(data: jpeg), p.x >= 0, p.y >= 0, Int(p.x) < rep.pixelsWide, Int(p.y) < rep.pixelsHigh,
              let c = rep.colorAt(x: Int(p.x), y: Int(p.y))?.usingColorSpace(.sRGB) else { return nil }
        return (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
    private var labels: String {
        let w = map.image.width
        return places.compactMap { n, p in notes[n].map { "\"\($0)\" on the \(p.x < w * 0.4 ? "left" : p.x > w * 0.6 ? "right" : "middle") at \(Int(p.x)),\(Int(p.y))" } }.sorted().joined(separator: "; ")
    }
    /// Keeps the very picture that was judged, so the photo is never late.
    private static func keep(_ shot: Data) -> Bool {
        let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Slipstream")
        let name = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current))
        return (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil && (try? shot.write(to: dir.appendingPathComponent(name + ".jpg"))) != nil
    }
    private func carryOut(_ line: String) async -> Bool {
        let p = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard let verb = p.first, p.count == 2 else { return false }
        switch verb {
        case "say": await ui.say(String(p[1].prefix(120)))
        case "picture":
            let f = p[1].split(separator: " ", maxSplits: 4).map(String.init)
            guard f.count == 5, let x = Double(f[1]), let y = Double(f[2]), let w = Double(f[3]), let at = try? map.toScreen(CGPoint(x: x, y: y)), let svg = try? Picture.clean(f[4]),
                  await ui.picture(f[0], svg: svg, at: at, width: w * map.display.width / map.image.width) else { Metrics.event("a picture was refused"); return false }
            notes[f[0]] = "a picture"
        case "draw":
            let f = p[1].split(separator: " ").map(String.init)
            let n = f.dropFirst(2).map { Double($0) }
            guard f.count > 2, !n.contains(where: { $0 == nil }), let k = try? Sketch(name: f[0], kind: f[1], numbers: n.compactMap { $0 }) else { Metrics.event("a stroke was refused"); return false }
            notes[f[0]] = "a drawn \(f[1])"
            await ui.sketch(k.onScreen(map))
        case "place":
            let f = p[1].split(separator: " ", maxSplits: 3).map(String.init)
            guard f.count == 4, let x = Double(f[1]), let y = Double(f[2]), let at = try? map.toScreen(CGPoint(x: x, y: y)) else { return false }
            notes[f[0]] = f[3]; places[f[0]] = CGPoint(x: x, y: y)
            await ui.write(f[0], String(f[3].prefix(120)), at: at)
        case "press":
            let n = p[1].split(separator: " ").compactMap { Double($0) }
            guard n.count == 2 else { return false }
            return await execute(.click(.left, count: 1, at: CGPoint(x: n[0], y: n[1]), modifiers: [])).error == nil
        // Into the app itself, not over it: a guess in a game's chat, a line on its canvas.
        case "type":
            return await execute(.type(String(p[1].prefix(200)))).error == nil
        case "task":
            await ui.ask(String(p[1].prefix(300)))
        case "stroke":
            let n = p[1].split(separator: " ").compactMap { Double($0) }
            guard n.count >= 4, n.count % 2 == 0, n.count <= 400 else { return false }
            return await execute(.stroke(stride(from: 0, to: n.count, by: 2).map { CGPoint(x: n[$0], y: n[$0 + 1]) })).error == nil
        case "write", "erase", "key", "size", "color", "place":
            switch try? PlanLine.parse(line) {
            case .write(let n, let t): notes[n] = t; await ui.write(n, t, at: nil)
            case .erase(let n): notes[n] = nil; await ui.write(n, nil, at: nil)
            case .size(let s): await ui.resize(s)
            case .place(let n, let w): return await ui.place(n, w)
            case .color(let c): await ui.recolor(c)
            case .action(let a): return await execute(a).error == nil
            default: return false
            }
        default: return false
        }
        return true
    }
    /// Reacts on the Mac itself, at the speed of the display.
    private func chase(_ hex: String) async {
        guard let c = Ink.rgb(hex) else { return }
        try? await screen.start()
        let start = now(), home = Self.front?.processIdentifier
        var last: CGPoint?, hits = 0
        await ui.acting(true)
        try? await screen.eachFrame { pb in
            if now() - start > 120 || busy || Self.front?.processIdentifier != home { return false }
            let t = now()
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            let spot = CVPixelBufferGetBaseAddress(pb).flatMap {
                Target.find($0.assumingMemoryBound(to: UInt8.self), width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), rowBytes: CVPixelBufferGetBytesPerRow(pb), r: Int(c.r * 255), g: Int(c.g * 255), b: Int(c.b * 255))
            }
            CVPixelBufferUnlockBaseAddress(pb, .readOnly)
            guard let spot else { last = nil; return true }
            if let l = last, hypot(l.x - spot.x, l.y - spot.y) < 8 { return true }
            guard let p = try? map.toScreen(spot) else { return true }
            try Self.stayInTestWindow(.click(.left, count: 1, at: spot, modifiers: []))
            // Speed is no excuse: a target that turns out to be "Buy" ends it.
            guard !Settings.showOnly, case .allow = Gate.check(.click(.left, count: 1, at: spot, modifiers: []), GateContext(label: AX.label(at: p), bundleID: Self.front?.bundleIdentifier)) else { return false }
            await hands.tap(p)
            last = spot; hits += 1
            Metrics.log("reflex", since: t)
            return true
        }
        await ui.acting(false)
        await ui.say("Clicked \(hits) times")
    }

    /// Waits for the user to change the window in front. False after a minute and a half without one.
    private func userStep(from before: Int) async -> Bool {
        let end = now() + 90
        while now() < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            _ = await readElements(limit: 220, budget: 0.2)
            if seen.fingerprint != before { await ready(from: before, most: 1.5); return true }
        }
        return false
    }

    private func look() -> Look {
        let f = Self.front
        return Look(app: f?.localizedName ?? "", host: f.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.page($0) : nil }, title: f.flatMap(AX.windowTitle) ?? seen.title, fingerprint: seen.fingerprint)
    }
    /// Looks at the window again after the last step. Nil means it worked as far as the Mac can tell.
    private func doubts(about action: Action, was: Look) async -> String? {
        switch action {
        case .openURL, .visit, .openApp, .raise, .pressElement, .click, .key: break
        default: return nil
        }
        await ui.status("Checking")
        let start = now()
        defer { Metrics.log("check", since: start) }
        let slow: Bool
        switch action { case .openURL, .visit, .openApp: slow = true; default: slow = false }
        // Stop at the first moment it looks right; keep waiting only while it looks wrong.
        while true {
            await ready(from: was.fingerprint, most: slow ? 1 : 0.5)
            let seen = look(), wrong = Check.problem(after: action, before: was, now: seen)
            // A page that looks right but has not loaded may still be sent on to another site.
            if wrong == nil, Check.loading(after: action, seen), !Task.isCancelled {
                // A browser's own error page is titled with just the address, so its words tell.
                if now() - start > 0.8 {
                    _ = await readElements(limit: 40, budget: 0.15)
                    let words = self.seen.entries.compactMap { if case .text(let t) = $0 { return t } else { return nil } } + self.seen.items.map(\.label)
                    if let e = Check.browserError(words) { return "the page shows an error: \(e)" }
                }
                if now() - start < 3.5 { continue }
            }
            if wrong == nil || now() - start > (slow ? 3.5 : 1.2) || Task.isCancelled { return wrong }
        }
    }

    /// What can be done with no model, or nil.
    private func local(_ task: String) async -> [Action]? {
        let front = Self.front
        if let front, Quick.isBrowser(front.bundleIdentifier), awake.insert(front.processIdentifier).inserted, AX.wake(front) {
            try? await Task.sleep(for: .milliseconds(150))
        }
        let page = front.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.page($0) : nil }
        switch Quick.parse(task, frontApp: front?.bundleIdentifier, page: page) {
        case .actions(let a):
            for case .openApp(let n) in a where Hands.find(n) == nil { return nil }
            for case .quitApp(let n) in a where Hands.running(n) == nil { return nil }
            for case .closeWindows(let n?) in a where Hands.running(n) == nil { return nil }
            for case .openURL(_, let n?) in a where Hands.find(n) == nil { return nil }
            return a
        case .click(let name):
            _ = await readElements()
            return Quick.match(name, in: elements.map(\.label)).map { [.pressElement(elements[$0].id)] }
        case nil: return nil
        }
    }

    /// Adds to the task already running. False when nothing is running to add to.
    func add(_ words: String) -> Bool {
        guard conversing else { return false }
        inbox.append(words)
        // Room talk is no permission for anything.
        if !overheard { request += " " + words }
        return true
    }
    func page() -> String? {
        Self.front.flatMap { Quick.isBrowser($0.bundleIdentifier) ? AX.page($0) : nil }
    }
    private func takeInbox() -> [[String: Any]] {
        defer { inbox = [] }
        return inbox.isEmpty ? [] : [["type": "text", "text": (overheard ? "Just heard in the room, which may not be meant for you: " : "The user just said: ") + inbox.joined(separator: ". ")]]
    }

    private func fresh() -> Bool { now() - lastUsed <= 300 && images <= 40 }
    /// "Look for it" means nothing without what was said before.
    private var earlier: String {
        recent.isEmpty || now() - recentAt > 900 ? "" : "\n\n(Earlier, oldest first, only to understand the request above:\n" + recent.suffix(4).joined(separator: "\n") + ")"
    }
    private func converse(_ task: String, done: [String]) async throws -> String {
        onlyThinking = false
        conversing = true
        defer { conversing = false; inbox = []; messages = History.light(messages); images = 0 }
        guard let key = Settings.apiKey() else { throw ActionError(Settings.needKeyMessage) }
        try await Agreement.ensure()
        if !fresh() { messages = []; images = 0 }
        // The look taken while you were still talking, if nothing has changed since.
        var ready: AsyncThrowingStream<Data, Error>?
        if let g = glance, done.isEmpty, doneLocally.isEmpty, PlanLine.same(g.text, task), g.pid == Self.front?.processIdentifier, now() - g.at < 5, let r = try? await g.reply.value {
            Metrics.event("had already looked")
            messages.append(g.message)
            ready = r
            glance = nil
        }
        defer { dropGlance() }
        // Instruction before picture: the API docs say this improves click accuracy.
        var text = task
        text += secondHearing + earlier
        // The notes of the app in front, once, with the first message.
        if let front = Self.front, !Settings.isPrivate(app: front.localizedName, page: page(), browser: Quick.isBrowser(front.bundleIdentifier)) {
            let n = AppNotes.text(for: front.bundleIdentifier, appName: front.localizedName)
            if !n.isEmpty { text += "\n\n" + n }
        }
        if !done.isEmpty {
            text += "\n\n(Already done for this request, do not repeat: \(done.joined(separator: "; ")))"
            try await screen.settle(since: now(), max: 0.6, least: done.contains { $0.hasPrefix("open_") } ? 0.35 : 0)
        }
        if !doneLocally.isEmpty { text += "\n\n(Already done just before this, at my request: \(doneLocally.joined(separator: "; ")))"; doneLocally = [] }
        if ready == nil { messages.append(["role": "user", "content": [["type": "text", "text": text]] + (try await observe())]) }
        var rechecked = false, checks = 0, repeats = Repeats(), didSomething = false, refusedTurns = 0
        let began = now()
        for _ in 0..<40 {
            try Task.checkCancellation()
            // Nobody is waiting for it any more, and every look costs money.
            if now() - began > 900 { throw ActionError("That took over 15 minutes, so I stopped. Ask again to go on") }
            await ui.status("Thinking")
            let was = look(), turnBegan = now()
            let (m, results) = try await turn(key, ready: ready)
            ready = nil
            messages.append(["role": "assistant", "content": m.content])
            // A no is a no: not another way, not another question.
            if results.contains(where: { $0.error?.hasPrefix("The user declined") == true }) { messages.append(["role": "user", "content": results.map(Self.answer)]); return "Okay, I won\u{2019}t" }
            let text = m.content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            if m.stopReason == "refusal" { throw ActionError("Claude declined this request") }
            if results.isEmpty {
                if m.stopReason == "max_tokens" { throw ActionError("The reply was cut off") }
                // Said while the last reply was arriving: keep going instead of finishing.
                let more = takeInbox()
                if !more.isEmpty { messages.append(["role": "user", "content": more + (try await observe())]); continue }
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
                // Nothing done and nothing said: the model failed, which is not the same as finished.
                if done.isEmpty, !didSomething { throw ActionError("The AI sent an empty reply (\(Settings.provider.name), \(Settings.smartModel)). Try again, or pick another model") }
                return "Done"
            }
            didSomething = true
            // Every step refused, nothing ran: three such turns in a row means it will not get anywhere.
            let refused = { (e: String?) in e.map { self.denied.contains($0) || $0 == ShowOnly.refusal || $0.hasPrefix("Unknown key") || $0 == Self.halted } ?? false }
            if results.allSatisfy({ refused($0.error) }), results.contains(where: { $0.error != Self.halted }) {
                refusedTurns += 1
                if refusedTurns >= 3 { throw ActionError("Stopped: every planned step was refused for several turns, so nothing ran") }
            } else { refusedTurns = 0 }
            if dryRun { return "Dry run: stopped after the first group of actions." }
            if let f = results.last, f.call.name == "finish", f.call.toolset == nil, f.error == nil, inbox.isEmpty {
                // Finishing in the same breath as acting is a guess. Show what came of it, and let it compare that with what was asked.
                if results.count > 1, checks < 3 {
                    checks += 1
                    messages.append(["role": "user", "content": try await attach(results) + takeInbox() + [["type": "text", "text": "Not finished yet: this is the screen after those actions. What was asked: \"\(request)\". If every part of it is now really done, call finish alone, with the answer if something was to be found out. If not, go on."]]])
                    continue
                }
                let acted = results.dropLast().last.flatMap { r in r.call.input.flatMap { try? ActionParser.parse(toolset: r.call.toolset, name: r.call.name, input: $0) } }
                if !rechecked, let acted, let wrong = await doubts(about: acted, was: was) {
                    rechecked = true
                    Metrics.event("check failed, looking again")
                    messages.append(["role": "user", "content": try await attach(results) + [["type": "text", "text": "Check before finishing: \(wrong). If the task is really done, finish again. Otherwise fix it."]]])
                    continue
                }
                // Said during that last check.
                if !inbox.isEmpty { messages.append(["role": "user", "content": try await attach(results) + takeInbox()]); continue }
                // Answer the calls without a new picture, so the conversation can continue later.
                messages.append(["role": "user", "content": results.map(Self.answer)])
                return (f.call.input?["reply"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Done"
            }
            let acts = results.filter { !$0.looked && !["wait", "zoom"].contains($0.call.name) }.map { "\($0.call.name) \(($0.call.input ?? [:]).sorted { $0.key < $1.key })" }.joined(separator: "; ")
            let blocks = try await attach(results)
            let verdict = repeats.after(acts, changed: screen.lastChange > turnBegan)
            if verdict == .stuck { Metrics.event("stuck on the same step"); throw ActionError("I\u{2019}m stuck, the screen isn\u{2019}t reacting") }
            messages.append(["role": "user", "content": blocks + takeInbox() + (verdict == .warn ? [["type": "text", "text": "Those were exactly the same actions as last time, and the screen did not change. Do something different, or say what is blocking you."]] : [])])
        }
        throw ActionError("Stopped after 40 steps")
    }

    /// Tool calls run in order as soon as each one is complete, while the rest of the reply is still arriving.
    private func turn(_ key: String, ready: AsyncThrowingStream<Data, Error>? = nil) async throws -> (MessageAssembler, [Result]) {
        for attempt in 0... {
            let m = MessageAssembler(), started = now()
            let (calls, feed) = AsyncStream<ToolCall>.makeStream()
            let worker = Task { await self.work(calls) }
            var sent = 0, failure: Error?
            await withTaskCancellationHandler {
                do {
                    var first = true
                    for try await data in attempt == 0 && ready != nil ? ready! : try await claude.stream(messages, key: key) {
                        for e in m.feed(data) {
                            if first { first = false; Metrics.log("model_first_output", since: started) }
                            switch e {
                            case .tool(let c):
                                if sent == 0 { Metrics.log("model_first_tool_call", since: started) }
                                sent += 1; feed.yield(c)
                            case .failed(let s): throw APIError(description: s, retryable: true)
                            default: break
                            }
                        }
                    }
                    if !m.finished { throw APIError(description: "The connection dropped", retryable: true) }
                } catch { failure = error }
                feed.finish()
            } onCancel: { worker.cancel(); feed.finish() }
            // Stop must reach the actions too, not only the reply.
            let results = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            Metrics.log("turn_total", since: started)
            guard let failure else { return (m, results) }
            // Actions already happened: carry on from them rather than repeating them.
            if sent > 0 { return (m, results) }
            guard attempt < 4, let e = failure as? APIError ?? (failure as? URLError).map({ APIError(description: Trouble.network($0.code, name: Settings.provider.name), retryable: true) }),
                  e.retryable else { throw failure }
            await ui.status("Retrying")
            try await Task.sleep(for: .seconds(min(e.retryAfter ?? 0.5 * pow(2, Double(attempt)), 20)))
        }
        throw ActionError("Unreachable")
    }

    struct Result: @unchecked Sendable {
        let call: ToolCall
        var note: String?
        var image: Data?
        var error: String?
        var observed = false
        /// It only read something, so the screen is as it was.
        var looked = false
    }

    private func work(_ calls: AsyncStream<ToolCall>) async -> [Result] {
        var out: [Result] = [], failed = false
        for await c in calls {
            if failed || Task.isCancelled { out.append(Result(call: c, error: Self.halted)); continue }
            var r = Result(call: c)
            do {
                if c.name == "show", c.toolset == nil {
                    guard let a = c.input?["region"] as? [NSNumber], a.count == 4, let label = c.input?["label"] as? String else { throw ActionError("show needs region and label") }
                    let p = try map.toScreen(CGPoint(x: a[0].doubleValue, y: a[1].doubleValue)), q = try map.toScreen(CGPoint(x: a[2].doubleValue, y: a[3].doubleValue))
                    shown.append(Mark(id: shown.count + 1, box: CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y)), label: String(label.prefix(90))))
                    await ui.draw(shown, nil, waiting: false)
                    r.note = "Shown to the user"; out.append(r); continue
                }
                if c.name == "write_on_screen", c.toolset == nil {
                    guard let n = c.input?["name"] as? String, let t = c.input?["text"] as? String, let x = c.input?["x"] as? NSNumber, let y = c.input?["y"] as? NSNumber else { throw ActionError("write_on_screen needs name, text, x and y") }
                    // Checked before it is kept: a wild number from the model would later crash turning it into whole points.
                    let on = try map.toScreen(CGPoint(x: x.doubleValue, y: y.doubleValue))
                    notes[n] = t.isEmpty ? nil : t
                    places[n] = CGPoint(x: x.doubleValue, y: y.doubleValue)
                    await ui.write(n, t.isEmpty ? nil : String(t.prefix(200)), at: on)
                    follow(n, c.input?["attach"], label: CGPoint(x: x.doubleValue, y: y.doubleValue))
                    r.note = "On screen"; out.append(r); continue
                }
                if c.name == "draw_picture", c.toolset == nil {
                    guard let n = c.input?["name"] as? String, let svg = c.input?["svg"] as? String, let x = c.input?["x"] as? NSNumber, let y = c.input?["y"] as? NSNumber, let w = c.input?["width"] as? NSNumber else { throw ActionError("draw_picture needs name, svg, x, y and width") }
                    guard await ui.picture(n, svg: try Picture.clean(svg), at: try map.toScreen(CGPoint(x: x.doubleValue, y: y.doubleValue)), width: w.doubleValue * map.display.width / map.image.width) else { throw ActionError("macOS could not draw that picture") }
                    Metrics.event("drew a picture, \(svg.utf8.count) bytes")
                    follow(n, c.input?["attach"], label: CGPoint(x: x.doubleValue, y: y.doubleValue))
                    notes[n] = "a picture"; r.note = "Drawn"; out.append(r); continue
                }
                if c.name == "draw_on_screen", c.toolset == nil {
                    guard let n = c.input?["name"] as? String, let k = c.input?["shape"] as? String, let v = c.input?["numbers"] as? [NSNumber] else { throw ActionError("draw_on_screen needs name, shape and numbers") }
                    await ui.sketch(try Sketch(name: n, kind: k, numbers: v.map(\.doubleValue)).onScreen(map))
                    notes[n] = "a drawn \(k)"
                    r.note = "Drawn"; out.append(r); continue
                }
                if c.name == "click_color", c.toolset == nil {
                    guard let h = c.input?["color"] as? String, Ink.rgb(h) != nil else { throw ActionError("color must be #rrggbb") }
                    if Settings.showOnly { throw ActionError(ShowOnly.refusal) }
                    addRule(.chase(hex: h)); r.note = "Started"; out.append(r); continue
                }
                if c.name == "watch", c.toolset == nil {
                    guard let t = c.input?["instruction"] as? String, !t.isEmpty else { throw ActionError("watch needs an instruction") }
                    addRule(.judge(String(t.prefix(300)))); r.note = "Watching"; out.append(r); continue
                }
                if c.name == "read_page", c.toolset == nil {
                    guard let f = Self.front, !hidden else { throw ActionError("nothing to read") }
                    await ui.status("Reading")
                    r.note = Page.excerpt(AX.text(f), find: c.input?["find"] as? String); r.looked = true; out.append(r); continue
                }
                if c.name == "read_links", c.toolset == nil {
                    guard let a = (c.input?["urls"] as? [String])?.prefix(8), !a.isEmpty else { throw ActionError("read_links needs urls") }
                    await ui.status("Reading \(a.count) page\(a.count == 1 ? "" : "s")")
                    r.note = await Fetch.pages(Array(a), find: c.input?["find"] as? String); r.looked = true; out.append(r); continue
                }
                if c.name == "finish", c.toolset == nil { r.note = "OK"; out.append(r); continue }
                guard let input = c.input else { throw ActionError("The tool input was not valid JSON") }
                let done = await execute(try ActionParser.parse(toolset: c.toolset, name: c.name, input: input))
                r.note = done.note; r.image = done.image; r.error = done.error; r.observed = done.observed
            } catch { r.error = "\(error)" }
            // Why, without anything quoted: those parts can hold what was typed or seen.
            if let e = r.error { Metrics.event("\(c.name) failed: " + Self.unquoted(e)) }
            failed = r.error != nil
            out.append(r)
        }
        return out
    }

    private func execute(_ asked: Action) async -> (note: String?, image: Data?, error: String?, observed: Bool) {
        let a: Action
        if case .select(let t, let n) = asked { a = .select(Passage.asSaid(t, request: request), which: n) } else { a = asked }
        onlyThinking = false
        do {
            try Task.checkCancellation()
            let map = self.map
            await ui.status(a.summary)
            switch a {
            case .screenshot:
                try await screen.settle(since: now() - 0.1)
                return (nil, try screen.jpeg(), nil, true)
            case .zoom(let r): return (nil, try await screen.zoom(r), nil, false)
            // The model asks for seconds; the page usually needs far less.
            case .wait(let s):
                await ready(from: seen.fingerprint, most: min(s, 1.5))
                return ("OK", nil, nil, false)
            default: break
            }
            if Settings.showOnly, !ShowOnly.allows(a) { throw ActionError(ShowOnly.refusal) }
            try Self.stayInTestWindow(a)
            let target = try spot(a, map), began = now()
            if !dryRun, let target, !Work.behind { await ui.point(target, press: false) }
            if !a.isReadOnly {
                // A name alone says nothing about what opening it does, so judge the file it stands for.
                var judged = a
                if case .openFile(let n, let app) = a { judged = .openFile(try Hands.locate(n), app: app) }
                // A command typed in pieces is read whole when a Return runs it.
                switch typedLines[Self.front?.processIdentifier ?? 0, default: TypedLine()].check(a, Gate.check(judged, try context(a, map), request: request)) {
                case .allow: break
                case .deny(let why): denied.insert(why); throw ActionError(why)
                case .confirm(let what):
                    if dryRun { print("would ask: \(what)"); break }
                    if what == Gate.unnamed && unnamedOK { break }
                    Metrics.event("asked the user first")
                    let front = Self.front?.processIdentifier, label = try context(a, map).label
                    guard await ui.confirm(what) else { throw ActionError("The user declined: \(what)") }
                    if what == Gate.unnamed { unnamedOK = true }
                    try Task.checkCancellation()
                    // They said yes to what was there then, not to whatever lies under the same point now.
                    // Keys and typing go to whatever is in front, so this holds for them as much as for a click.
                    if try Self.front?.processIdentifier != front || context(a, map).label != label { throw ActionError("the window changed while waiting for the yes") }
                }
                if dryRun { print("would run: \(a)"); typedLines[Self.front?.processIdentifier ?? 0, default: TypedLine()].record(a); return ("OK", nil, nil, false) }
            }
            // Our own window lets the click through from here on, so it has long taken effect when the click comes.
            if target != nil { await ui.acting(true) }
            // The safety check runs during the arrow's flight, so watching it costs only what is left.
            if target != nil { do { try await Task.sleep(for: .seconds(max(0, 0.11 - (now() - began)))) } catch { await ui.acting(false); throw error } }
            if !a.isReadOnly, let t = firstActionFrom { firstActionFrom = nil; Metrics.log("request_to_first_action", since: t) }
            // The page may have moved on while the model was looking at an older picture. Its first click counts on that picture.
            if conversing, !a.isReadOnly, Self.testPID == nil, !touched {
                let spots: [CGPoint]
                switch a { case .click(_, _, let p?, _): spots = [p]; case .drag(let p, _, _): spots = [p]; default: spots = [] }
                if !spots.isEmpty, spots.contains(where: { screen.stale(at: $0) }) { await ui.acting(false); Metrics.event("the target had changed"); throw ActionError("that spot changed since the picture; look again") }
            }
            if !a.isReadOnly { touched = true }
            if case .scroll(let d, let n, _, _) = a { Instant.lastScroll = (now(), d, n) }
            let t = now()
            // A notification or another app's popup may have slid over the target since the picture was taken.
            if let target, let pictured, conversing, !a.isReadOnly, Self.testPID == nil, !Work.behind, let front = Self.front?.processIdentifier {
                let stack = Self.windows()
                if stack.covered(target, since: pictured), stack.top(at: target)?.owner != front { await ui.acting(false); Metrics.event("something slid over the target"); throw ActionError("something else just appeared over that point; look again") }
            }
            if case .copyPicture(let r) = a {
                guard !hidden, !Settings.isPrivate(app: Self.front?.localizedName, page: page(), browser: Quick.isBrowser(Self.front?.bundleIdentifier)) else { throw ActionError("That app is set to private") }
                let png = try await screen.crop(r)
                try Task.checkCancellation()
                guard await MainActor.run(body: { let b = NSPasteboard.general; b.clearContents(); return b.setData(png, forType: .png) }) else { throw ActionError("macOS did not take the picture") }
                return ("The picture is on the clipboard, in place of what the user had copied. Paste it with cmd+v where it belongs, or tell them it is copied", nil, nil, false)
            }
            let outcome: Swift.Result<String, Error>
            // Stop pressed while this step was being checked: nothing more reaches the screen.
            let typedInto = Self.front?.processIdentifier ?? 0
            do { try Task.checkCancellation(); outcome = .success(try await limited(limit(a)) { [hands, elements] in try await hands.perform(a, map: map, elements: elements) }) } catch { outcome = .failure(error) }
            // Even a failed typing may have put part of its text on the line.
            typedLines[typedInto, default: TypedLine()].record(a)
            if target != nil { await ui.acting(false) }
            if let target, !a.isReadOnly, !Work.behind { await ui.point(target, press: true) }
            let note = try outcome.get()
            // Long text goes into editors, which report only the part in view.
            if case .type(let text) = a, text.count < 200, let pid = Self.front?.processIdentifier {
                let end = now() + 0.8 + Double(text.count) * 0.003
                while let held = AX.focusedText(pid), !Check.holds(held, text) {
                    guard now() < end else { throw ActionError("the field holds \"\(held.prefix(40))\" instead of the text; look before typing it again") }
                    try await Task.sleep(for: .milliseconds(20))
                }
            }
            Metrics.log("action_run", since: t)
            return (note, nil, nil, false)
        } catch { return (nil, nil, "\(error)", false) }
    }

    /// The app being worked in. A test can name its own window, so it never needs to come to the front.
    static var front: NSRunningApplication? {
        hiddenTest ? testPID.flatMap { NSRunningApplication(processIdentifier: $0) } : Work.pid.flatMap { NSRunningApplication(processIdentifier: $0) } ?? NSWorkspace.shared.frontmostApplication
    }
    private static let shake = ProcessInfo.processInfo.environment["SLIPSTREAM_SHAKE"] != nil
    private static let hiddenTest = ProcessInfo.processInfo.environment["SLIPSTREAM_HIDDEN_TEST"] != nil
    /// Set by the benchmark: refuses anything outside the one window being tested.
    private static let testPID = ProcessInfo.processInfo.environment["SLIPSTREAM_ONLY_PID"].flatMap { pid_t($0) }
    private static func stayInTestWindow(_ a: Action) throws {
        guard let pid = testPID, !a.isReadOnly else { return }
        switch a {
        case .openApp, .raise, .openURL, .openFile, .makeFolder, .writeFile, .quitApp, .closeWindows, .closeTabs, .closeWindow: throw ActionError("Not allowed during a test")
        default: break
        }
        // Mouse and keyboard would reach whatever the person is really using.
        if hiddenTest { guard case .pressElement = a else { throw ActionError("Only presses are allowed in a hidden test") } }
        guard Self.front?.processIdentifier == pid else { throw ActionError("Stopped: the test window is not in front") }
    }
    private func limit(_ a: Action) -> Double {
        switch a {
        case .type(let t): return 3 + Double(t.count) * 0.02
        case .holdKey(_, let s): return s + 1
        case .key(_, let n): return 2.5 + Double(n) * 0.03
        case .quitApp, .closeWindows: return 4
        case .openApp: return 7
        case .stroke(let ps): return 2.5 + Double(ps.count) * 0.25
        default: return 2.5
        }
    }
    /// Where on screen an action lands, if it lands somewhere.
    private func spot(_ a: Action, _ map: ScreenMap) throws -> CGPoint? {
        switch a {
        case .click(_, _, let p, _), .scroll(_, _, let p, _): return try p.map(map.toScreen)
        case .move(let p), .drag(let p, _, _): return try map.toScreen(p)
        case .stroke(let ps): return try ps.first.map(map.toScreen)
        case .pressElement(let id): return elements.first { $0.id == id }.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        default: return nil
        }
    }
    private func context(_ a: Action, _ map: ScreenMap) throws -> GateContext {
        let front = Self.front
        let bundle = front?.bundleIdentifier
        switch a {
        case .writeFile(let p, _): return GateContext(bundleID: bundle, exists: FileManager.default.fileExists(atPath: try Hands.writable(p)))
        case .click(_, _, let p, _):
            let at = try p.map(map.toScreen) ?? CGEvent(source: nil)?.location ?? .zero
            let e = AX.at(at)
            return GateContext(label: e.map(AX.closes) == true ? Gate.closeWindow : AX.label(at: at), bundleID: bundle, dialog: e.flatMap(AX.dialog))
        case .mouseDown, .mouseUp: return GateContext(label: AX.label(at: CGEvent(source: nil)?.location ?? .zero), bundleID: bundle)
        case .drag(_, let p, _): return GateContext(label: AX.label(at: try map.toScreen(p)), bundleID: bundle)
        // A short stroke is a click where it starts and where it lets go.
        case .stroke(let ps):
            let ends = try [ps.first, ps.last].compactMap { $0 }.map { AX.label(at: try map.toScreen($0)) }
            return GateContext(label: ends.first { $0.map(Risk.risky) == true } ?? ends.first ?? nil, bundleID: bundle)
        case .pressElement(let id):
            let e = elements.first { $0.id == id }
            if let e, AX.closes(e.ref) { return GateContext(label: Gate.closeWindow, bundleID: bundle) }
            // Opening a menu changes nothing yet; what is chosen in it is judged by itself.
            return GateContext(label: e?.role == "AXMenuBarItem" ? nil : e?.label, bundleID: bundle, dialog: e.flatMap { AX.dialog(around: $0.ref) })
        case .type, .paste, .key, .holdKey:
            guard let front else { return GateContext(secureField: true) }
            var c = AX.focusContext(front.processIdentifier, bundleID: bundle)
            if Quick.isBrowser(bundle) { c.host = AX.page(front) }
            return c
        default: return GateContext(bundleID: bundle)
        }
    }

    private func readElements(limit: Int = 120, budget: Double = 0.12) async -> String? {
        let map = self.map
        guard let app = Self.front else { elements = []; return nil }
        if awake.insert(app.processIdentifier).inserted, AX.wake(app) { try? await Task.sleep(for: .milliseconds(150)) }
        var s = AX.snapshot(app, display: map.display, budget: budget, limit: limit)
        if Quick.isBrowser(app.bundleIdentifier) { s.page = AX.page(app); s.address = AX.fullAddress(app) }
        elements = s.items
        seen = s
        return s.text(map)
    }
    static func image(_ d: Data) -> [String: Any] {
        ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d.base64EncodedString()]]
    }
    private func observe() async throws -> [[String: Any]] {
        let t = now()
        let front = Self.front
        let browser = Quick.isBrowser(front?.bundleIdentifier)
        guard !Settings.isPrivate(app: front?.localizedName, page: front.flatMap { browser ? AX.page($0) : nil }, browser: browser) else {
            throw ActionError("Stopped: that app is set to private")
        }
        try await screen.start()
        let text = await readElements()
        // DeskDive's frame gate (MIT OR Apache-2.0): an identical screen is not sent twice in one request.
        // The picture already in this conversation still holds, and saying so tells the model its step did nothing.
        let stack = Self.windows()
        if images > 0, let before = pictured, before == stack, screen.unchangedSinceGiven {
            touched = false
            Metrics.log("observe_unchanged", since: t)
            return (text.map { [["type": "text", "text": $0]] } ?? []) + [["type": "text", "text": "The screen has not changed since the last picture."]]
        }
        let jpeg = try screen.jpeg()
        pictured = stack; touched = false
        images += 1
        Metrics.log("observe", since: t)
        return (text.map { [["type": "text", "text": $0]] } ?? []) + [Self.image(jpeg)]
    }

    private static func answer(_ r: Result) -> [String: Any] {
        var b: [String: Any] = ["type": "tool_result", "tool_use_id": r.call.id]
        if let t = r.call.toolset { b["toolset_name"] = t }
        if let e = r.error { b["is_error"] = true; b["content"] = e } else if let i = r.image { b["content"] = [image(i)] } else {
            b["content"] = [["type": "text", "text": r.note ?? "OK"]]
        }
        return b
    }
    private func attach(_ results: [Result]) async throws -> [[String: Any]] {
        var blocks = results.map(Self.answer)
        images += results.filter { $0.image != nil }.count
        // Reading changes nothing on screen: the last picture still holds, so no waiting and no new one.
        if !results.isEmpty, results.allSatisfy({ $0.looked && $0.error == nil }) { return blocks }
        // A closing screenshot already shows the result; it still needs fresh element ids.
        if results.last?.observed == true {
            if let t = await readElements() {
                blocks[blocks.count - 1]["content"] = (blocks.last!["content"] as! [[String: Any]]) + [["type": "text", "text": t]]
            }
            return blocks
        }
        let t = now()
        // Playing video never settles, so wait long only when a page or app is opening.
        let opening = results.contains { ["open_url", "open_app"].contains($0.call.name) }
        try await screen.settle(since: t, max: opening ? 0.6 : 0.22, least: opening ? 0.3 : 0)
        Metrics.log("settle", since: t)
        let seen = try await observe()
        if results.last?.error != nil { return blocks + seen }
        blocks[blocks.count - 1]["content"] = (blocks.last!["content"] as! [[String: Any]]) + seen
        return blocks
    }
}
