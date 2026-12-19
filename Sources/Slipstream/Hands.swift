import AppKit
import ApplicationServices
import Carbon
import os
import SlipstreamCore

/// Every event we post carries this mark, so our own input is never mistaken for the user's.
let ownEventMark: Int64 = 0x534C4950

/// Gives up waiting after `seconds`, whatever the work is doing.
func limited<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let job = Task { try await work() }
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { c in
            let once = OSAllocatedUnfairLock<CheckedContinuation<T, Error>?>(initialState: c)
            let take = { @Sendable in once.withLock { let c = $0; $0 = nil; return c } }
            let timer = Task { try await Task.sleep(for: .seconds(seconds)); job.cancel(); take()?.resume(throwing: ActionError("It did not respond in time")) }
            Task { do { let v = try await job.value; timer.cancel(); take()?.resume(returning: v) } catch { timer.cancel(); take()?.resume(throwing: error) } }
        }
    } onCancel: { job.cancel() }
}

/// Where a character is on the keyboard, and what must be held to get it.
struct KeySpot: Sendable { var code: CGKeyCode, extra: CGEventFlags }

/// Performs actions one at a time, off the main thread.
actor Hands {
    private let source = CGEventSource(stateID: .hidSystemState)
    private var layout: [String: KeySpot]
    private var buttonDown = false
    private var keyHeld: KeyCombo?
    private var pressed: AXUIElement?
    private var marked: (field: AXUIElement, text: String)?
    init(layout: [String: KeySpot]) { self.layout = layout }
    func setLayout(_ l: [String: KeySpot]) { layout = l }

    /// Key positions for the keyboard layout in use. Must run on the main thread.
    @MainActor static func currentLayout() -> [String: KeySpot] {
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var map: [String: KeySpot] = [:]
        data.withUnsafeBytes { raw in
            let l = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!
            // Plain keys first. On many layouts "=" or "[" needs Shift or Option, and a shortcut then needs it too.
            for (state, extra) in [(UInt32(0), CGEventFlags()), (2, .maskShift), (8, .maskAlternate), (10, [.maskShift, .maskAlternate])] {
                for code in 0..<UInt16(51) {
                    var dead: UInt32 = 0, n = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    UCKeyTranslate(l, code, UInt16(kUCKeyActionDown), state, UInt32(LMGetKbdType()),
                                   OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &chars)
                    let s = String(utf16CodeUnits: chars, count: n)
                    if !s.isEmpty, map[s] == nil { map[s] = KeySpot(code: code, extra: extra) }
                }
            }
        }
        return map
    }

    func perform(_ action: Action, map: ScreenMap, elements: [Element]) async throws -> String {
        // The last gate: no path to the mouse, keyboard, apps or files gets past it.
        if Settings.showOnly, !ShowOnly.allows(action) { throw ActionError(ShowOnly.refusal) }
        try Task.checkCancellation()
        // Words selected by the step before: what comes now replaces or changes those.
        let chosen = marked
        marked = nil
        if let chosen, let pid = Agent.front?.processIdentifier {
            switch action {
            case .type, .paste, .key:
                guard let f = AX.element(AX.application(pid), kAXFocusedUIElementAttribute), CFEqual(f, chosen.field) else { throw ActionError("the cursor left the field with the selected words; press the field and select again") }
            default: break
            }
        }
        // Only a press right before counts as choosing a field.
        let field = pressed
        pressed = nil
        if case .pressElement(let id) = action, let e = elements.first(where: { $0.id == id }), AX.textRoles.contains(e.role) { pressed = e.ref }
        switch action {
        case .click(let b, let n, let p, let mods):
            try await click(b, n, try p.map(map.toScreen) ?? mouse(), try Keys.flags(mods))
        case .pressElement(let id):
            if let pid = Agent.front?.processIdentifier, case let s = AX.stillWaking(pid), s > 0 { try await Task.sleep(for: .seconds(s)) }
            guard let e = elements.first(where: { $0.id == id }) else { throw ActionError("No element \(id) in the latest list") }
            // The list may be seconds old, and web pages reuse their parts: the same button can be another one by now.
            if let was = e.own, let name = AX.string(e.ref, kAXTitleAttribute) ?? AX.string(e.ref, kAXDescriptionAttribute), name.prefix(80) != was.prefix(80) { throw ActionError("that control changed to \"\(name.prefix(40))\"; look again") }
            // A slow answer means the press is being handled. Clicking as well would press twice, the second time on whatever appears next.
            let pressed = AX.textRoles.contains(e.role) ? AXError.actionUnsupported : AXUIElementPerformAction(e.ref, kAXPressAction as CFString)
            if pressed != .success, pressed != .cannotComplete {
                // It may have moved since the list was made.
                if let pid = behind, AX.textRoles.contains(e.role), Work.focus(e.ref, pid) { return "OK" }
                // Gone from the page: its old spot now holds something else.
                guard pressed != .invalidUIElement, let f = AX.frame(e.ref) else { throw ActionError("that control is gone; look again") }
                try await click(.left, 1, CGPoint(x: f.midX, y: f.midY), [])
                // Typing before the field has the cursor loses the first letters, or all of them.
                let end = now() + 0.4
                while AX.textRoles.contains(e.role), AX.get(e.ref, kAXFocusedAttribute) as? Bool != true, now() < end { try await Task.sleep(for: .milliseconds(10)) }
                // Then typing would go wherever the cursor was before. Put it there directly, or say so.
                if AX.textRoles.contains(e.role), AX.get(e.ref, kAXFocusedAttribute) as? Bool == false, let pid = Agent.front?.processIdentifier, !Work.focus(e.ref, pid), !AX.inTextField(pid) { throw ActionError("the field \"\(e.label.prefix(40))\" did not take the cursor") }
            }
        case .move(let p):
            post(buttonDown ? .leftMouseDragged : .mouseMoved, try map.toScreen(p))
        case .mouseDown: buttonDown = true; post(.leftMouseDown, mouse())
        case .mouseUp: buttonDown = false; post(.leftMouseUp, mouse())
        case .cursorPosition:
            let p = map.toImage(mouse())
            return "X=\(Int(p.x)), Y=\(Int(p.y))"
        case .drag(let a, let b, let mods):
            let a = try map.toScreen(a), b = try map.toScreen(b), f = try Keys.flags(mods)
            post(.mouseMoved, a, flags: f)
            buttonDown = true
            post(.leftMouseDown, a, flags: f)
            var end = b
            defer { post(.leftMouseUp, end, flags: f); buttonDown = false }
            for i in 1...12 {
                // Stopped halfway: carry it back and let go where it was picked up, not over whatever lies there.
                do { try await Task.sleep(for: .milliseconds(10)) } catch { end = a; post(.leftMouseDragged, a, flags: f); throw error }
                let t = CGFloat(i) / 12
                post(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), flags: f)
            }
        case .volume(let v):
            // Standard Additions run in this process: no permission to control another app is needed.
            var e: NSDictionary?
            guard NSAppleScript(source: "set volume output volume \(v)\(v == 0 ? " with output muted" : " without output muted")")?.executeAndReturnError(&e) != nil else { throw ActionError("Could not set the volume") }
            return "Volume is \(v)%"
        case .stroke(let points):
            let pts = try points.map(map.toScreen)
            guard let a = pts.first else { return "OK" }
            post(.mouseMoved, a)
            buttonDown = true
            post(.leftMouseDown, a)
            var last = a
            defer { post(.leftMouseUp, last); buttonDown = false }
            // Steps of about 6 points, so a canvas sees a smooth line and not a few far-apart dots.
            for b in pts.dropFirst() {
                let n = max(1, min(40, Int((hypot(b.x - last.x, b.y - last.y) / 6).rounded(.up))))
                for i in 1...n {
                    try await Task.sleep(for: .milliseconds(4))
                    let t = CGFloat(i) / CGFloat(n)
                    post(.leftMouseDragged, CGPoint(x: last.x + (b.x - last.x) * t, y: last.y + (b.y - last.y) * t))
                }
                last = b
            }
        case .scroll(let d, let amount, let p, let mods):
            if let p { post(.mouseMoved, try map.toScreen(p)) }
            // The wheel goes to whatever is under the pointer, which may be another app or screen.
            // Over a video the wheel may turn its volume down instead, so it goes to a free spot of the page.
            else if let f = Agent.front, let w = AX.frontFrame(f), let spot = AX.scrollSpot(in: w, pointer: mouse()) { post(.mouseMoved, spot) }
            let f = try Keys.flags(mods)
            // Apps behind others ignore the wheel. Their scroll bar can be set, and web pages know Page Down.
            if behind != nil, d == .up || d == .down {
                let pages = max(1, Int((Double(amount) / Double(Instant.page)).rounded()))
                if AX.scroll(at: mouse(), pages: d == .down ? pages : -pages) { return "OK" }
                for _ in 0..<pages { let k = try Keys.parse(d == .down ? "pagedown" : "pageup"); try key(k, down: true); try key(k, down: false); try await Task.sleep(for: .milliseconds(60)) }
                return "OK"
            }
            for _ in 0..<amount {
                try Task.checkCancellation()
                let y: Int32 = d == .up ? 3 : d == .down ? -3 : 0, x: Int32 = d == .left ? 3 : d == .right ? -3 : 0
                let e = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)
                send(e, f)
                try await Task.sleep(for: .milliseconds(8))
            }
        case .type(let text): try await type(text, over: chosen != nil)
        case .select(let words, let which):
            if let pid = Agent.front?.processIdentifier, case let s = AX.stillWaking(pid), s > 0 { try await Task.sleep(for: .seconds(s)) }
            guard let pid = Agent.front?.processIdentifier, let f = try AX.select(words, which: which, pid: pid, fields: elements.filter { AX.textRoles.contains($0.role) && $0.label != Page.addressBar }.map(\.ref), pressed: field) else { throw ActionError("could not select \"\(words.prefix(40))\" in a field") }
            marked = (f, AX.get(f, kAXValueAttribute) as? String ?? "")
            return "OK"
        case .paste(let text):
            // A canvas takes a paste where the pointer is, and not while it rests on a menu or button.
            if let f = Agent.front, !AX.inTextField(f.processIdentifier), let w = AX.frontFrame(f) {
                post(.mouseMoved, CGPoint(x: w.minX + w.width * 0.38, y: w.minY + w.height * 0.8))
                try await Task.sleep(for: .milliseconds(40))
            }
            let board = NSPasteboard.general
            let old = (board.pasteboardItems ?? []).map { i in i.types.compactMap { t in i.data(forType: t).map { (t, $0) } } }
            board.clearContents()
            board.setString(text, forType: .string)
            // Clipboard managers leave out what carries this mark.
            board.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
            let mine = board.changeCount
            try key(Keys.parse("cmd+v"), down: true); try key(Keys.parse("cmd+v"), down: false)
            // The app reads it a moment later. Then the user gets their own clipboard back, unless they copied something new.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                guard board.changeCount == mine else { return }
                board.clearContents()
                board.writeObjects(old.map { pairs in let i = NSPasteboardItem(); pairs.forEach { i.setData($0.1, forType: $0.0) }; return i })
            }
        case .key(let k, let times):
            let c = try Keys.parse(k)
            for _ in 0..<times {
                try Task.checkCancellation()
                try key(c, down: true); try key(c, down: false)
                try await Task.sleep(for: .milliseconds(8))
            }
            if let chosen, c.flags.isEmpty, c.named == 51 || c.named == 117 {
                let end = now() + 0.6
                while AX.get(chosen.field, kAXValueAttribute) as? String == chosen.text {
                    guard now() < end else { throw ActionError("the selected words are still there") }
                    try await Task.sleep(for: .milliseconds(15))
                }
            }
        case .holdKey(let k, let s):
            let c = try Keys.held(k)
            try key(c, down: true)
            keyHeld = c
            defer { try? key(c, down: false); keyHeld = nil }
            try await Task.sleep(for: .seconds(s))
        case .wait(let s): try await Task.sleep(for: .seconds(s))
        case .openApp(let name): return try await open(name)
        case .raise(let pid, let name, let title):
            guard AX.raise(pid, title: title) else { throw ActionError("Could not switch to \(name)") }
            Work.move(to: pid)
            let end = now() + 1
            while now() < end, Agent.front?.processIdentifier != pid { try await Task.sleep(for: .milliseconds(15)) }
        case .makeFolder(let raw):
            guard let p = Files.path(raw, home: NSHomeDirectory()) else { throw ActionError("folders can only be made inside your home folder") }
            try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        case .writeFile(let raw, let text):
            let p = try Self.writable(raw), url = URL(fileURLWithPath: p)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // The user agreed to replace it; the old one can still be had back from the Trash.
            if FileManager.default.fileExists(atPath: p) { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            try Data(text.utf8).write(to: url, options: .withoutOverwriting)
        case .openFile(let raw, let name):
            let url = URL(fileURLWithPath: try Self.locate(raw))
            guard let name else {
                if Work.behind, let app = NSWorkspace.shared.urlForApplication(toOpen: url) { try await self.hand([url], to: app); break }
                guard NSWorkspace.shared.open(url) else { throw ActionError("Could not open \(url.lastPathComponent)") }
                break
            }
            guard let app = Self.find(name) ?? Self.running(name)?.bundleURL else { throw ActionError("No app named \(name) is installed. If it is a website, online game or service, open its site instead (a Google search for the name if unsure of the address)") }
            // "Show it in Finder" means the file selected in its folder, not opened.
            var dir: ObjCBool = false
            if Bundle(url: app)?.bundleIdentifier == "com.apple.finder", FileManager.default.fileExists(atPath: url.path, isDirectory: &dir), !dir.boolValue, !Work.behind {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return "Shown in Finder: \(url.lastPathComponent)"
            }
            if Work.behind { try await self.hand([url], to: app); break }
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, _ in }
            let id = Bundle(url: app)?.bundleIdentifier, end = now() + 1.5
            while now() < end, Agent.front?.bundleIdentifier != id { try await Task.sleep(for: .milliseconds(15)) }
        case .quitApp(let name):
            guard let app = Self.running(name) else { throw ActionError("\(name) is not open") }
            // A polite quit: the app can still ask about unsaved work.
            guard app.terminate() else { throw ActionError("\(app.localizedName ?? name) refused to close") }
            // Ask the system directly: isTerminated only updates when the main run loop gets a turn.
            let pid = app.processIdentifier, end = now() + 3
            func alive() -> Bool { kill(pid, 0) == 0 }
            while alive(), now() < end { try await Task.sleep(for: .milliseconds(25)) }
            if alive() { return "\(app.localizedName ?? name) is still open. It may be asking about unsaved work." }
        case .moveWindow(let to):
            guard let f = Agent.front else { throw ActionError("No window in front") }
            return try AX.moveWindow(f.processIdentifier, to: to)
        case .closeWindow:
            guard let f = Agent.front, AX.closeWindows(f, frontOnly: true) > 0 else { throw ActionError("No window to close") }
        case .closeTabs:
            let front = Agent.front, last = Settings.store.string(forKey: "browser")
            guard let b = Quick.isBrowser(front?.bundleIdentifier) ? front : NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == last }),
                  AX.closeWindows(b, frontOnly: true) > 0 else { return "No tabs open" }
        case .closeWindows(let name):
            let apps: [NSRunningApplication]
            if let name {
                guard let a = Self.running(name) else { throw ActionError("\(name) is not open") }
                apps = [a]
            } else {
                apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
            }
            let n = apps.reduce(0) { $0 + AX.closeWindows($1) }
            if n == 0 { return "No windows to close" }
            try await Task.sleep(for: .milliseconds(500))
            // Finder's desktop is not a window anyone can close.
            let left = apps.filter { $0.bundleIdentifier != "com.apple.finder" && AX.windowCount($0) > 0 }.compactMap(\.localizedName)
            return left.isEmpty ? "Closed \(n) window\(n == 1 ? "" : "s")" : "Still open: \(left.prefix(3).joined(separator: ", "))"
        case .visit(let s) where Work.behind:
            return try await perform(.openURL(s, app: nil), map: map, elements: elements)
        case .visit(let s):
            try key(Keys.parse("cmd+l"), down: true); try key(Keys.parse("cmd+l"), down: false)
            try await Task.sleep(for: .milliseconds(60))
            try await type(s)
            // Drop any ending the address bar suggested, or it would open that instead.
            for k in ["forwarddelete", "Return"] { try key(Keys.parse(k), down: true); try key(Keys.parse(k), down: false) }
        case .openURL(let s, let name):
            guard let url = URL(string: s) else { throw ActionError("Bad web address") }
            let front = Agent.front
            // Stay in the browser already in use unless another was named.
            // Next best is the browser used last, if it is still running; the Mac's default comes last.
            let used = Settings.store.string(forKey: "browser").flatMap { id in NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == id } }
            let app = name.flatMap(Self.find) ?? (Quick.isBrowser(front?.bundleIdentifier) ? front?.bundleURL : nil) ?? used?.bundleURL
            if Work.behind, let app = app ?? NSWorkspace.shared.urlForApplication(toOpen: url) { try await self.hand([url], to: app); break }
            if let app { NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, _ in } }
            else if !NSWorkspace.shared.open(url) { throw ActionError("Could not open the page") }
        case .screenshot, .zoom, .copyPicture: break
        }
        return "OK"
    }

    /// A click with no settling time, for targets that will not wait.
    func tap(_ p: CGPoint) { guard !Settings.showOnly else { return }; post(.mouseMoved, p); post(.leftMouseDown, p); post(.leftMouseUp, p) }

    /// Never leave the user's mouse button held after a stop.
    func release() {
        if buttonDown { buttonDown = false; post(.leftMouseUp, mouse()) }
        if let c = keyHeld { keyHeld = nil; try? key(c, down: false) }
    }

    /// In the background our pointer is only a thought: where the last click went.
    private var ghost: CGPoint?
    private var behind: pid_t? { Work.behind ? Agent.front?.processIdentifier : nil }
    private func mouse() -> CGPoint { behind != nil ? ghost ?? .zero : CGEvent(source: nil)?.location ?? .zero }
    private func send(_ e: CGEvent?, _ f: CGEventFlags) {
        e?.flags = f
        e?.setIntegerValueField(.eventSourceUserData, value: ownEventMark)
        if let pid = behind { e?.postToPid(pid) } else { e?.post(tap: .cghidEventTap) }
    }
    private func post(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left, clicks: Int = 1, flags: CGEventFlags = []) {
        let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: p, mouseButton: b)
        e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        aim(e, p)
        send(e, flags)
    }
    /// Tells an app in the background which of its windows an event is for.
    private func aim(_ e: CGEvent?, _ p: CGPoint) {
        guard let pid = behind else { return }
        ghost = p
        guard let w = Work.window(pid, at: p) else { return }
        for f in [UInt32(91), 92] { e?.setIntegerValueField(CGEventField(rawValue: f)!, value: w) }
    }
    private func click(_ b: MouseButton, _ n: Int, _ p: CGPoint, _ f: CGEventFlags) async throws {
        let (d, u, c): (CGEventType, CGEventType, CGMouseButton) = b == .left ? (.leftMouseDown, .leftMouseUp, .left)
            : b == .right ? (.rightMouseDown, .rightMouseUp, .right) : (.otherMouseDown, .otherMouseUp, .center)
        if let pid = behind, b == .left, n == 1, f.isEmpty, Work.press(at: p, in: pid) { ghost = p; return }
        post(.mouseMoved, p)
        try await Task.sleep(for: .milliseconds(12))
        for i in 1...n { post(d, p, c, clicks: i, flags: f); post(u, p, c, clicks: i, flags: f) }
    }
    private func key(_ c: KeyCombo, down: Bool) throws {
        guard let spot = c.named.map({ KeySpot(code: $0, extra: []) }) ?? c.character.flatMap({ layout[$0] }) else {
            // Characters that need shift on this layout are typed as text.
            guard c.flags.subtracting(.maskShift).isEmpty, let s = c.character else { throw ActionError("Key not on this keyboard layout") }
            if down { unicode(s) }
            return
        }
        // Letting go of a lone Shift or Command must leave nothing held.
        let lone = (55...59).contains(spot.code) && !down
        send(CGEvent(keyboardEventSource: source, virtualKey: spot.code, keyDown: down), lone ? [] : c.flags.union(spot.extra))
    }
    private func unicode(_ s: String) {
        let u = Array(s.utf16)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
            e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
            send(e, [])
        }
    }
    private func type(_ text: String, over: Bool = false) async throws {
        if !over, let pid = behind, !text.contains(where: { $0.isNewline || $0 == "\t" }), Work.insert(text, in: pid) { return }
        var chunk = ""
        // Web pages check each key press (typing games, search-as-you-type, editors built in a page), and several letters in one event can lose some.
        let keyByKey = Quick.isBrowser(Agent.front?.bundleIdentifier)
        func flush() async throws {
            guard !chunk.isEmpty else { return }
            unicode(chunk); chunk = ""
            try await Task.sleep(for: .milliseconds(6))
        }
        // Keys go to whatever is in front. If another app comes forward mid-way, the rest would land there.
        let target = behind == nil ? Agent.front?.processIdentifier : nil
        var typed = 0
        for ch in text {
            try Task.checkCancellation()
            typed += 1
            if let target, typed % 12 == 0, let now = Agent.front?.processIdentifier, now != target {
                throw ActionError("Stopped typing: \(Agent.front?.localizedName ?? "another app") came to the front")
            }
            // A browser behind other windows sometimes ignores text sent in one piece, but never a real key.
            if over && behind != nil || keyByKey, !ch.isNewline, ch != "\t", let spot = layout[String(ch)] {
                try await flush()
                for down in [true, false] { send(CGEvent(keyboardEventSource: source, virtualKey: spot.code, keyDown: down), spot.extra) }
                try await Task.sleep(for: .milliseconds(keyByKey ? 7 : 4))
            } else if keyByKey, !ch.isNewline, ch != "\t" {
                // No key for it on this keyboard (an accent, an emoji): still one character per event.
                try await flush()
                chunk = String(ch)
                try await flush()
            } else if ch.isNewline || ch == "\t" {
                try await flush()
                let c = KeyCombo(flags: [], named: ch == "\t" ? 48 : 36, character: nil)
                try key(c, down: true); try key(c, down: false)
                try await Task.sleep(for: .milliseconds(6))
            } else {
                if chunk.utf16.count + String(ch).utf16.count > 16 { try await flush() }
                chunk.append(ch)
            }
        }
        try await flush()
    }
    /// Opened means a window can be seen, not only that the app came to the front: on a cold start that takes a while longer.
    private func open(_ name: String) async throws -> String {
        guard let url = Self.find(name) else { throw ActionError("No app named \(name)") }
        if Work.behind { try await hand([], to: url); return "OK" }
        let id = Bundle(url: url)?.bundleIdentifier
        func front() -> NSRunningApplication? { Agent.front.flatMap { $0.bundleIdentifier == id ? $0 : nil } }
        if let f = front(), Self.shows(f.processIdentifier) { return "OK" }
        // Also when it is in front already: this is what makes an app without a window bring one up.
        // Not awaited: some apps report back only after their first window, which can take many seconds.
        func ask() { NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in } }
        ask()
        // Going on before it is in front would type into the app that was there before.
        let start = now()
        var again = false, frontAt: Double?
        while now() - start < 6 {
            if let f = front() {
                if Self.shows(f.processIdentifier) { return "OK" }
                if frontAt == nil { frontAt = now() }
                if !again, now() - frontAt! > 1.2 { again = true; ask() }
                // Some apps live in the menu bar and have no window at all.
                if now() - frontAt! > 3.5 { return "\(name) is open but shows no window" }
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ActionError("\(name) is still starting")
    }
    /// Opens an app, files or addresses without bringing anything forward, and goes on working there.
    private func hand(_ what: [URL], to app: URL) async throws {
        let c = NSWorkspace.OpenConfiguration()
        c.activates = false
        func it() -> NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == app.standardizedFileURL } }
        if what.isEmpty { NSWorkspace.shared.openApplication(at: app, configuration: c) { _, _ in } } else { NSWorkspace.shared.open(what, withApplicationAt: app, configuration: c) { _, _ in } }
        let end = now() + 8
        while now() < end {
            if let a = it(), Self.shows(a.processIdentifier) { Work.move(to: a.processIdentifier); _ = AX.wake(a); return }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw ActionError("\(app.deletingPathExtension().lastPathComponent) is still starting")
    }
    /// Whether an app has a real window on one of the screens right now.
    static func shows(_ pid: pid_t) -> Bool {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0, let b = w[kCGWindowBounds as String] as? [String: CGFloat], (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return false }
            return (b["Width"] ?? 0) > 120 && (b["Height"] ?? 0) > 80
        }
    }
    /// A path that exists, or the best match for a name anywhere in the home folder, from the Mac's own index.
    static func locate(_ raw: String) throws -> String {
        let home = NSHomeDirectory()
        if let p = Files.path(raw, home: home), FileManager.default.fileExists(atPath: p) { return p }
        let name = (raw as NSString).lastPathComponent
        guard name.count > 1 else { throw ActionError("No file or folder named \(raw)") }
        let q = Process(), out = Pipe()
        q.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        q.arguments = ["-onlyin", home, "-name", name]
        q.standardOutput = out; q.standardError = FileHandle.nullDevice
        try q.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if q.isRunning { q.terminate() } }
        let found = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").prefix(400).map(String.init)
        if let best = Files.best(found, name: name) { return best }
        // Nothing by that name: perhaps it was misheard. Look where people keep things, the named place first.
        let spots = [Files.path((raw as NSString).deletingLastPathComponent, home: home)].compactMap { $0 } + ["Desktop", "Documents", "Downloads"].map { home + "/" + $0 }
        for d in spots {
            if let n = Files.near(name, in: (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []) { return d + "/" + n }
        }
        throw ActionError("No file or folder named \(name)")
    }
    /// The real place a new file would go, with links followed, or an error when that is somewhere it must not.
    static func writable(_ raw: String) throws -> String {
        let home = NSHomeDirectory()
        var raw = raw
        // "trip/plan.txt" without a place: the folder of that name, wherever it is.
        let parent = (raw as NSString).deletingLastPathComponent
        if !parent.isEmpty, !raw.hasPrefix("/"), !raw.hasPrefix("~"), !FileManager.default.fileExists(atPath: home + "/" + parent), let found = try? locate(parent) { raw = found + "/" + (raw as NSString).lastPathComponent }
        guard let p = Files.path(raw, home: home), Files.mayWrite(p, home: home) else { throw ActionError("files can only be written in your own folders, not hidden ones") }
        func follow(_ p: String) -> String? { p.withCString { c in guard let r = realpath(c, nil) else { return nil }; defer { free(r) }; return String(cString: r) } }
        // The file, and perhaps its folder, may not exist yet: follow links in the part that does, then add the rest.
        var there = p, rest: [String] = []
        while follow(there) == nil, there != "/" { rest.insert((there as NSString).lastPathComponent, at: 0); there = (there as NSString).deletingLastPathComponent }
        let real = ([follow(there) ?? there] + rest).joined(separator: "/")
        guard Files.mayWrite(real, home: follow(home) ?? home) else { throw ActionError("that folder leads outside your own folders") }
        var dir: ObjCBool = false
        if FileManager.default.fileExists(atPath: real, isDirectory: &dir), dir.boolValue { throw ActionError("a folder has that name already") }
        return real
    }
    static func running(_ name: String) -> NSRunningApplication? {
        let want = name.lowercased(), apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        func title(_ a: NSRunningApplication) -> String { a.localizedName?.lowercased() ?? "" }
        if let a = apps.first(where: { title($0) == want }) { return a }
        let some = apps.filter { title($0).split(separator: " ").contains(Substring(want)) || want.split(separator: " ").contains(Substring(title($0))) }
        return some.count == 1 ? some[0] : nil
    }
    static func find(_ name: String) -> URL? {
        let want = name.lowercased().replacingOccurrences(of: ".app", with: "")
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    "/System/Cryptexes/App/System/Applications", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"]
        let apps = dirs.flatMap { d in
            ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.map { URL(fileURLWithPath: d + "/" + $0) }
        }
        func base(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
        // The name shown in Finder, which on a Mac in another language is not the file name.
        func shown(_ u: URL) -> String { FileManager.default.displayName(atPath: u.path).lowercased().replacingOccurrences(of: ".app", with: "") }
        return apps.first { base($0) == want } ?? apps.first { shown($0) == want }
            ?? apps.filter { base($0).split(separator: " ").contains(Substring(want)) }.min { base($0).count < base($1).count }
    }
}
