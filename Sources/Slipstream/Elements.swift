import AppKit
import ApplicationServices
import Carbon
import os
import SlipstreamCore

struct Element: @unchecked Sendable {
    let id: Int
    let role: String
    var label: String
    let frame: CGRect
    let ref: AXUIElement
    /// The name it carried itself, as opposed to one found around it.
    var own: String?
}

struct ElementSnapshot: Sendable {
    var app = ""
    var title = ""
    var page: String?
    var address: String?
    var items: [Element] = []
    /// Controls and words in reading order, so a price stays next to its product.
    enum Entry: Sendable { case control(Int), text(String) }
    var entries: [Entry] = []
    var state: [Int: String] = [:]
    /// A web page was found with something in it.
    var pageRead = false
    var fingerprint: Int {
        var h = Hasher()
        h.combine(title)
        for e in entries { switch e { case .control(let i): h.combine(items[i].label); h.combine(state[i]); case .text(let t): h.combine(t) } }
        return h.finalize()
    }

    func text(_ map: ScreenMap) -> String {
        func clean(_ s: String) -> String {
            ShownText.clean(s).replacingOccurrences(of: "<", with: "(").replacingOccurrences(of: ">", with: ")")
        }
        var out = "<screen_elements app=\"\(clean(app))\" window=\"\(clean(title))\"\(page.map { " site=\"\(clean($0))\"" } ?? "")\(address.map { " address=\"\(clean($0))\"" } ?? "")>\n"
        for e in items {
            let c = map.toImage(CGPoint(x: e.frame.midX, y: e.frame.midY))
            out += "\(e.id) \(e.role.dropFirst(2)) \"\(clean(e.label))\" \(Int(c.x)),\(Int(c.y))\(e.role == "AXTextArea" && Settings.pageText ? state[e.id - 1].map { " holds " + clean($0) } ?? "" : "")\n"
        }
        return out + "</screen_elements>"
    }
}

/// Reads controls from the accessibility tree: exact positions, no vision needed.
/// Password fields seen on screen, so pictures can black them out before they are sent.
enum SecureFields {
    private static let seen = OSAllocatedUnfairLock<(pid: pid_t, rects: [CGRect], at: Double)>(initialState: (0, [], 0))
    /// A reading cut short by its time or size limit only adds: fields it did not reach may still be on screen.
    static func note(_ pid: pid_t, _ rects: [CGRect], complete: Bool) {
        seen.withLock { old in
            let keep = !complete && old.pid == pid && now() - old.at < 2.5 ? old.rects.filter { r in !rects.contains(r) } : []
            old = (pid, rects + keep, now())
        }
    }
    /// From the last reading of the front app's window, plus the focused field if it is one, read now.
    static func current() -> [CGRect] {
        guard let pid = Agent.front?.processIdentifier else { return [] }
        var out = seen.withLock { $0.pid == pid && now() - $0.at < 2.5 ? $0.rects : [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        var v: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() {
            let f = v as! AXUIElement
            if [AX.string(f, kAXSubroleAttribute), AX.string(f, kAXRoleAttribute)].contains("AXSecureTextField"), let r = AX.frame(f) { out.append(r) }
        }
        return out
    }
}

struct OpenWindow: Sendable { let pid: pid_t, app: String, title: String, screen: String }

enum AX {
    /// Every screen, left to right, in the same top-left coordinates as windows.
    static func screens() -> [(id: CGDirectDisplayID, bounds: CGRect)] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetActiveDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).map { ($0, CGDisplayBounds($0)) }.sorted { $0.bounds.minX < $1.bounds.minX }
    }
    static func screenName(_ i: Int, of n: Int) -> String {
        n == 2 ? ["left screen", "right screen"][i] : n == 3 ? ["left screen", "middle screen", "right screen"][i] : "screen \(i + 1) from the left"
    }
    static func screenIndex(_ r: CGRect, in s: [CGRect]) -> Int? {
        s.firstIndex(where: { $0.contains(CGPoint(x: r.midX, y: r.midY)) }) ?? s.indices.max(by: { s[$0].intersection(r).width * s[$0].intersection(r).height < s[$1].intersection(r).width * s[$1].intersection(r).height })
    }
    /// The title of the window in front now, not when it was last read.
    static func windowTitle(_ app: NSRunningApplication) -> String? {
        let e = application(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.3)
        return (element(e, kAXFocusedWindowAttribute) ?? element(e, kAXMainWindowAttribute)).flatMap { string($0, kAXTitleAttribute) }
    }
    /// Which screen the window in front is on, when there is more than one.
    static func frontScreen(_ pid: pid_t?) -> String {
        let s = screens().map(\.bounds)
        guard s.count > 1, let pid else { return "" }
        let app = application(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let w = element(app, kAXFocusedWindowAttribute), let r = frame(w), let i = screenIndex(r, in: s) else { return "" }
        return "\(s.count) screens; this window is on the \(screenName(i, of: s.count))"
    }
    /// The focused window onto another screen, at the same place and size relative to that screen, made to fit.
    static func moveWindow(_ pid: pid_t, to: String) throws -> String {
        let all = screens(), s = all.map(\.bounds)
        guard s.count > 1 else { throw ActionError("There is only one screen") }
        let app = application(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let w = element(app, kAXFocusedWindowAttribute), let r = frame(w), let from = screenIndex(r, in: s) else { throw ActionError("No window to move") }
        let target: Int
        switch to {
        case "left": target = 0
        case "right": target = s.count - 1
        case "middle": guard s.count == 3 else { throw ActionError("There is no middle screen") }; target = 1
        case "next": target = (from + 1) % s.count
        case "previous": target = (from + s.count - 1) % s.count
        default: guard let n = Int(to), (1...s.count).contains(n) else { throw ActionError("There are only \(s.count) screens") }; target = n - 1
        }
        if target == from { return "The window is already on the \(screenName(from, of: s.count))" }
        // The part below the menu bar and beside the Dock, turned into top-left coordinates.
        let primary = CGDisplayBounds(CGMainDisplayID()).height
        let area = NSScreen.screens.first(where: { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == all[target].id })
            .map { CGRect(x: $0.visibleFrame.minX, y: primary - $0.visibleFrame.maxY, width: $0.visibleFrame.width, height: $0.visibleFrame.height) } ?? s[target]
        let src = s[from]
        var size = CGSize(width: min(r.width, area.width), height: min(r.height, area.height))
        // A window filling its screen fills the new one.
        if r.width >= src.width * 0.9, r.height >= src.height * 0.8 { size = area.size }
        var p = CGPoint(x: area.minX + (r.minX - src.minX) / src.width * area.width, y: area.minY + max(0, r.minY - src.minY) / src.height * area.height)
        p.x = min(max(p.x, area.minX), area.maxX - size.width); p.y = min(max(p.y, area.minY), area.maxY - size.height)
        // Moved first, then sized: some apps refuse a size that does not fit the screen they are on.
        var pp = p, ss = size
        guard let pv = AXValueCreate(.cgPoint, &pp), AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv) == .success else { throw ActionError("The window would not move") }
        if let sv = AXValueCreate(.cgSize, &ss) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, sv) }
        if let sv = AXValueCreate(.cgSize, &ss) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, sv) }
        guard let now = frame(w), screenIndex(now, in: s) == target else { throw ActionError("The window did not move. It may be full screen") }
        return "Moved to the \(screenName(target, of: s.count))"
    }
    /// Windows the user can see on any screen, other than the one in front.
    static func otherWindows(front: pid_t?) -> [OpenWindow] {
        let screens = screens().map(\.bounds)
        func place(_ r: CGRect) -> String {
            guard screens.count > 1, let i = screens.firstIndex(where: { $0.contains(CGPoint(x: r.midX, y: r.midY)) }) else { return "" }
            return screenName(i, of: screens.count)
        }
        var out: [OpenWindow] = [], skippedFront = false
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
            guard w[kCGWindowLayer as String] as? Int == 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let app = w[kCGWindowOwnerName as String] as? String, let title = w[kCGWindowName as String] as? String, !title.isEmpty,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 200, r.height > 120 else { continue }
            if pid == front, !skippedFront { skippedFront = true; continue }
            if Settings.isPrivate(app: app, page: title) { continue }
            out.append(OpenWindow(pid: pid, app: app, title: String(title.prefix(90)), screen: place(r)))
        }
        return Array(out.prefix(12))
    }
    static func raise(_ pid: pid_t, title: String) -> Bool {
        let app = application(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let all = get(app, kAXWindowsAttribute) as? [AXUIElement],
              let w = all.first(where: { (string($0, kAXTitleAttribute) ?? "").hasPrefix(title) || title.hasPrefix(string($0, kAXTitleAttribute) ?? "\u{0}") }) ?? all.first else { return false }
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        if Work.behind { return true }
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        return AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
    }
    static let actionable: Set<String> = [
        "AXButton", "AXLink", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem",
        "AXMenuBarItem", "AXMenuButton", "AXComboBox", "AXSlider", "AXDisclosureTriangle", "AXSwitch", "AXSearchField", "AXOption",
    ]
    private static let disguised: Set<String> = ["AXStaticText", "AXGroup", "AXCell", "AXRow", "AXImage"]
    private static func pressable(_ e: AXUIElement) -> Bool {
        var names: CFArray?
        return AXUIElementCopyActionNames(e, &names) == .success && (names as? [String])?.contains(kAXPressAction) == true
    }
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private static let attributes = [
        kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPositionAttribute, kAXSizeAttribute,
        kAXChildrenAttribute, kAXPlaceholderValueAttribute, kAXEnabledAttribute, kAXValueAttribute, kAXSubroleAttribute,
    ] as [String]

    static func get(_ e: AXUIElement, _ a: String) -> AnyObject? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
    static func string(_ e: AXUIElement, _ a: String) -> String? {
        guard let s = get(e, a) as? String, !s.isEmpty else { return nil }
        return s
    }
    static func element(_ e: AXUIElement, _ a: String) -> AXUIElement? {
        guard let v = get(e, a), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private static func value<T: BitwiseCopyable>(_ v: AnyObject, _ t: AXValueType, _ zero: T) -> T? {
        guard CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var out = zero
        return AXValueGetValue(v as! AXValue, t, &out) ? out : nil
    }

    static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        return app
    }
    /// Presses the close button, so each app can still ask about unsaved work.
    static func closeWindows(_ app: NSRunningApplication, frontOnly: Bool = false) -> Int {
        let e = application(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.5)
        let all = frontOnly ? [element(e, kAXFocusedWindowAttribute)].compactMap { $0 } : get(e, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return all.filter { w in element(w, kAXCloseButtonAttribute).map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false }.count
    }
    static func windowCount(_ app: NSRunningApplication) -> Int { (get(application(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement])?.count ?? 0 }
    private static let wokenAt = OSAllocatedUnfairLock<[pid_t: Double]>(initialState: [:])
    /// A browser asked for its controls for the first time builds them twice, and quietly drops a press that comes in between.
    static func stillWaking(_ pid: pid_t) -> Double { wokenAt.withLock { w in w[pid].map { max(0, 2.2 - (now() - $0)) } ?? 0 } }
    /// Chromium and Electron build their tree only when asked.
    /// Returns true when the app was asked and needs a moment to answer.
    @discardableResult static func wake(_ app: NSRunningApplication) -> Bool {
        let e = application(app.processIdentifier), pid = app.processIdentifier
        if !["AXManualAccessibility", "AXEnhancedUserInterface"].contains(where: { get(e, $0) as? Bool == true }) { wokenAt.withLock { if $0[pid] == nil { $0[pid] = now() } } }
        if AXUIElementSetAttributeValue(e, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success { return true }
        guard Quick.isBrowser(app.bundleIdentifier) else { return false }
        // Chrome and Brave report an error here and then do it anyway, so the reply says nothing.
        AXUIElementSetAttributeValue(e, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        return true
    }

    /// One IPC per node, stopped by a time budget so a huge page cannot stall the agent.
    static func snapshot(_ running: NSRunningApplication, display: CGRect, budget: Double = 0.12, limit: Int = 120) -> ElementSnapshot {
        var snap = ElementSnapshot(app: running.localizedName ?? "")
        let app = application(running.processIdentifier)
        guard let win = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) else { return snap }
        snap.title = String((string(win, kAXTitleAttribute) ?? "").prefix(100))
        let deadline = now() + budget
        // Depth first is reading order, and reaches the page itself much sooner than level by level.
        var stack: [(AXUIElement, Int?)] = [(win, nil)]
        let browser = Quick.isBrowser(running.bundleIdentifier)
        // The menu bar, and whatever menu is open under it. Closed menus are left out: they are not on screen.
        if let bar = element(app, kAXMenuBarAttribute), let heads = get(bar, kAXChildrenAttribute) as? [AXUIElement] {
            for h in heads.dropFirst() {
                let open = get(h, kAXSelectedAttribute) as? Bool == true
                if let t = string(h, kAXTitleAttribute), let p = get(h, kAXPositionAttribute).flatMap({ value($0, .cgPoint, CGPoint.zero) }), let z = get(h, kAXSizeAttribute).flatMap({ value($0, .cgSize, CGSize.zero) }), z.width > 2 {
                    snap.items.append(Element(id: snap.items.count + 1, role: "AXMenuBarItem", label: t, frame: CGRect(origin: p, size: z), ref: h))
                    snap.entries.append(.control(snap.items.count - 1))
                }
                if open, let menus = get(h, kAXChildrenAttribute) as? [AXUIElement] { stack += menus.map { ($0, nil) } }
            }
        }
        var i = 0, chars = 0, held = 0, secure: [CGRect] = []
        defer { SecureFields.note(running.processIdentifier, secure, complete: stack.isEmpty) }
        while let (e, parent) = stack.popLast(), i < 4000, snap.items.count < limit, now() < deadline {
            i += 1
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, attributes as CFArray, [], &raw) == .success,
                  let v = raw as [AnyObject]?, v.count == attributes.count, let role = v[0] as? String else { continue }
            if role == "AXWebArea", let kids = v[5] as? [AXUIElement], !kids.isEmpty { snap.pageRead = true }
            let pos = value(v[3], .cgPoint, CGPoint.zero), size = value(v[4], .cgSize, CGSize.zero)
            let frame = pos.flatMap { p in size.map { CGRect(origin: p, size: $0) } }
            if let f = frame, f.width > 1, f.height > 1, !f.intersects(display) { continue }
            if v[9] as? String == "AXSecureTextField" || role == "AXSecureTextField", let f = frame { secure.append(f) }
            var label = [v[1], v[2], v[6]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
            var mine = parent
            // Web pages build their own dropdowns, rows and cards, which read as plain text or boxes. If one can be pressed, it is a control.
            var kind = role
            if parent == nil, disguised.contains(role), let f = frame, f.height > 6, f.height < 140, pressable(e) {
                kind = "AXOption"
                if label.isEmpty, role == "AXStaticText" { label = v[8] as? String ?? "" }
            }
            if actionable.contains(kind), let f = frame, f.width > 2, f.height > 2, (v[7] as? Bool) != false {
                label = String(label.prefix(80))
                snap.items.append(Element(id: snap.items.count + 1, role: kind, label: label, frame: f.intersection(display), ref: e, own: [v[1], v[2]].compactMap { $0 as? String }.first { !$0.isEmpty }))
                mine = snap.items.count - 1
                snap.entries.append(.control(snap.items.count - 1))
                // What is typed or ticked, but never a password.
                if v[9] as? String != "AXSecureTextField" {
                    if textRoles.contains(role), let t = v[8] as? String, !t.isEmpty {
                        // A longer text is there to be worked on, and that takes knowing what it says.
                        let most = role == "AXTextArea" ? min(1500, max(60, 3000 - held)) : 60
                        held += min(t.count, most)
                        snap.state[snap.items.count - 1] = "\"\(t.prefix(most).replacingOccurrences(of: "\n", with: "\\n"))\"\(t.count > most ? " (and more)" : "")"
                    }
                    if ["AXCheckBox", "AXRadioButton", "AXSwitch"].contains(role), let n = v[8] as? Int { snap.state[snap.items.count - 1] = n == 0 ? "off" : "on" }
                }
            } else if role == "AXStaticText", let p = parent, snap.items[p].label.isEmpty, !textRoles.contains(snap.items[p].role) {
                snap.items[p].label = String((v[8] as? String ?? label).prefix(80))
            } else if role == "AXStaticText", parent == nil, chars < 3500, let t = v[8] as? String {
                let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.count > 1 { let c = String(t.prefix(240)); chars += c.count; snap.entries.append(.text(c)) }
            }
            if let kids = v[5] as? [AXUIElement] { stack.append(contentsOf: kids.prefix(300).reversed().map { ($0, mine) }) }
        }
        // Buttons that are only a picture: ask for their tooltip.
        for i in snap.items.indices where snap.items[i].label.isEmpty && now() < deadline + 0.05 { if let n = name(snap.items[i].ref) { snap.items[i].label = String(n.prefix(80)) } }
        // The address field looks like a search box to anyone who only reads its name.
        if browser { for i in snap.items.indices where textRoles.contains(snap.items[i].role) && now() < deadline + 0.08 && !inPage(snap.items[i].ref) { snap.items[i].label = Page.addressBar; snap.items[i].own = nil } }
        return snap
    }

    /// Host of the page in front, read from the browser itself, or nil.
    static func page(_ app: NSRunningApplication) -> String? { address(app).map { $0.host() ?? "" } }
    /// Address without its query, which often holds private tokens.
    static func place(_ app: NSRunningApplication) -> String? {
        address(app).flatMap { u in u.host().map { $0 + (u.path() == "/" ? "" : u.path()) } }
    }
    static func fullAddress(_ app: NSRunningApplication) -> String? { address(app).flatMap(Page.address) }
    private static func address(_ app: NSRunningApplication) -> URL? {
        let e = application(app.processIdentifier)
        guard let w = element(e, kAXFocusedWindowAttribute) ?? element(e, kAXMainWindowAttribute) else { return nil }
        if let d = string(w, kAXDocumentAttribute), let u = URL(string: d) { return u }
        let end = now() + 0.08
        var queue = [w], i = 0
        while i < queue.count, i < 500, now() < end {
            let x = queue[i]
            i += 1
            if string(x, kAXRoleAttribute) == "AXWebArea" {
                return get(x, kAXURLAttribute) as? URL
            }
            queue += get(x, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return nil
    }

    /// Every line of text in the window or page in front, seen or not, with the addresses of links.
    static func text(_ app: NSRunningApplication, budget: Double = 1.2) -> [String] {
        let e = application(app.processIdentifier)
        guard let win = element(e, kAXFocusedWindowAttribute) ?? element(e, kAXMainWindowAttribute) else { return [] }
        let end = now() + budget
        func walk(_ root: AXUIElement, page: Bool) -> [String] {
            var out: [String] = [], stack = [root], i = 0
            while let x = stack.popLast(), i < 12_000, now() < end {
                i += 1
                let role = string(x, kAXRoleAttribute) ?? ""
                if page, role == "AXWebArea" { return walk(x, page: false) }
                if role == "AXStaticText" { if let t = string(x, kAXValueAttribute) { out.append(t) }; continue }
                if role == "AXLink", !page {
                    let inside = walk(x, page: true).joined(separator: " "), name = inside.isEmpty ? string(x, kAXTitleAttribute) ?? string(x, kAXDescriptionAttribute) ?? "" : inside
                    let to = (get(x, kAXURLAttribute) as? URL)?.absoluteString ?? ""
                    if !name.isEmpty { out.append(to.hasPrefix("http") && to.count < 220 ? "[\(name)](\(to))" : name) }
                    continue
                }
                if role == "AXImage", let d = string(x, kAXDescriptionAttribute), d.count > 2 { out.append("(picture: \(d.prefix(100)))") }
                if let kids = get(x, kAXChildrenAttribute) as? [AXUIElement] { stack.append(contentsOf: kids.reversed()) }
            }
            return out
        }
        return walk(win, page: Quick.isBrowser(app.bundleIdentifier))
    }
    static func inPage(_ e: AXUIElement) -> Bool {
        var cur: AXUIElement? = e
        for _ in 0..<60 { guard let c = cur else { return false }; if string(c, kAXRoleAttribute) == "AXWebArea" { return true }; cur = element(c, kAXParentAttribute) }
        return true
    }
    /// Boxes for longer text are where messages are written. Search and address fields have one line.
    static func inMessageBox(_ pid: pid_t) -> Bool { element(application(pid), kAXFocusedUIElementAttribute).map { string($0, kAXRoleAttribute) == "AXTextArea" } ?? false }
    static func inTextField(_ pid: pid_t) -> Bool { element(application(pid), kAXFocusedUIElementAttribute).map { textRoles.contains(string($0, kAXRoleAttribute) ?? "") } ?? false }
    static func frontFrame(_ app: NSRunningApplication) -> CGRect? {
        let e = application(app.processIdentifier)
        return (element(e, kAXFocusedWindowAttribute) ?? element(e, kAXMainWindowAttribute)).flatMap(frame)
    }
    /// Where a control is at this moment, or nil when it is gone.
    static func frame(_ e: AXUIElement) -> CGRect? {
        var p = CGPoint.zero, z = CGSize.zero
        guard let a = get(e, kAXPositionAttribute), CFGetTypeID(a) == AXValueGetTypeID(), AXValueGetValue(a as! AXValue, .cgPoint, &p),
              let b = get(e, kAXSizeAttribute), CFGetTypeID(b) == AXValueGetTypeID(), AXValueGetValue(b as! AXValue, .cgSize, &z), z.width > 1, z.height > 1 else { return nil }
        return CGRect(origin: p, size: z)
    }
    /// Name of whatever is under a point, climbing from an icon or text to its button.
    static func label(at p: CGPoint) -> String? {
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.15)
        var hit: AXUIElement?
        if Work.behind { hit = at(p) } else { guard AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &hit) == .success else { return nil } }
        if hit == nil { return nil }
        // Our own bar may lie over the target. What counts is what the click will reach.
        var owner: pid_t = 0
        if let h = hit, AXUIElementGetPid(h, &owner) == .success, owner == getpid() {
            guard let f = Agent.front, f.processIdentifier != owner else { return nil }
            let app = AXUIElementCreateApplication(f.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.15)
            hit = nil
            guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success else { return nil }
        }
        var e = hit
        return ControlName.pick({
            guard let cur = e else { return nil }
            e = element(cur, kAXParentAttribute)
            let role = string(cur, kAXRoleAttribute) ?? ""
            // What someone typed in a field is not the field's name.
            if textRoles.contains(role) { return (role, string(cur, kAXTitleAttribute)) }
            return (role, name(cur) ?? (role == "AXStaticText" ? string(cur, kAXValueAttribute) : nil))
        }, actionable: actionable, isText: textRoles)
    }

    /// The name of a control, also when it is only an icon: its tooltip, or the name its maker gave it.
    static func name(_ e: AXUIElement) -> String? {
        for a in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] { if let s = string(e, a) { return s } }
        return string(e, kAXIdentifierAttribute).flatMap { id in id.count < 40 && id.contains { "-_ ".contains($0) } && !id.contains(where: \.isNumber) ? id.replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression) : nil }
    }
    static func at(_ p: CGPoint) -> AXUIElement? {
        guard let f = Agent.front else { return nil }
        let app = AXUIElementCreateApplication(f.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var hit: AXUIElement?
        return AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success ? hit : nil
    }
    /// A video or media player is under this point. The wheel over one may change its volume or seek instead of moving the page.
    static func overMedia(_ p: CGPoint) -> Bool {
        var cur = at(p)
        for _ in 0..<8 {
            guard let e = cur else { return false }
            let words = [kAXRoleAttribute, kAXRoleDescriptionAttribute, kAXDescriptionAttribute, kAXTitleAttribute].compactMap { string(e, $0)?.lowercased() }.joined(separator: " ")
            if words.contains("video") || words.contains("player") || words.contains("audio") { return true }
            if string(e, kAXRoleAttribute) == "AXWebArea" || string(e, kAXRoleAttribute) == "AXWindow" { return false }
            cur = element(e, kAXParentAttribute)
        }
        return false
    }
    /// A spot in the window where the wheel moves the page: the pointer if it is fine there, else the first free one of a few.
    static func scrollSpot(in w: CGRect, pointer: CGPoint) -> CGPoint? {
        if w.contains(pointer), !overMedia(pointer) { return nil }
        let tries = [(0.5, 0.5), (0.5, 0.8), (0.85, 0.6), (0.15, 0.6), (0.5, 0.95)].map { CGPoint(x: w.minX + w.width * $0.0, y: w.minY + w.height * $0.1) }
        return tries.first { !overMedia($0) } ?? tries[0]
    }
    /// Moves the scroll bar of the list or page around a point by so many windows. False when it has none to move.
    static func scroll(at p: CGPoint, pages: Int) -> Bool {
        var cur = at(p)
        for _ in 0..<12 {
            guard let e = cur else { return false }
            if string(e, kAXRoleAttribute) == "AXScrollArea", let bar = element(e, kAXVerticalScrollBarAttribute), let v = get(bar, kAXValueAttribute) as? Double {
                // The bar runs from 0 to 1 over everything that does not fit.
                let seen = frame(e)?.height ?? 600, all = (get(e, kAXChildrenAttribute) as? [AXUIElement])?.compactMap { frame($0)?.height }.max() ?? seen * 2
                let step = all > seen ? Double(seen / (all - seen)) * 0.85 : 1
                return AXUIElementSetAttributeValue(bar, kAXValueAttribute as CFString, min(1, max(0, v + step * Double(pages))) as CFNumber) == .success
            }
            cur = element(e, kAXParentAttribute)
        }
        return false
    }
    /// The red button of a window, whatever it calls itself.
    static func closes(_ e: AXUIElement) -> Bool { string(e, kAXSubroleAttribute) == "AXCloseButton" }
    /// What the dialog around a control says. An "OK" means whatever is written above it.
    static func dialog(around e: AXUIElement) -> String? {
        var cur: AXUIElement? = e
        for _ in 0..<14 {
            guard let c = cur else { return nil }
            let role = string(c, kAXRoleAttribute) ?? "", kind = string(c, kAXSubroleAttribute) ?? ""
            if role == "AXSheet" || ["AXDialog", "AXSystemDialog", "AXApplicationDialog", "AXApplicationAlertDialog", "AXApplicationAlert"].contains(kind) {
                var out: [String] = string(c, kAXTitleAttribute).map { [$0] } ?? [], stack = [c], n = 0
                while let x = stack.popLast(), n < 120 {
                    n += 1
                    // A form to fill in, such as a new email, is no question to answer.
                    if textRoles.contains(string(x, kAXRoleAttribute) ?? "") { return nil }
                    if string(x, kAXRoleAttribute) == "AXStaticText", let t = string(x, kAXValueAttribute), !out.contains(t) { out.append(t) }
                    stack.append(contentsOf: ((get(x, kAXChildrenAttribute) as? [AXUIElement]) ?? []).reversed())
                }
                let t = out.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
                return t.isEmpty ? nil : String(t.prefix(200))
            }
            if role == "AXWindow" || role == "AXApplication" { return nil }
            cur = element(c, kAXParentAttribute)
        }
        return nil
    }

    /// What the field with the cursor holds, or nil when it is a password or cannot be read.
    static func focusedText(_ pid: pid_t) -> String? {
        guard let f = element(application(pid), kAXFocusedUIElementAttribute), textRoles.contains(string(f, kAXRoleAttribute) ?? ""),
              string(f, kAXSubroleAttribute) != "AXSecureTextField" else { return nil }
        return get(f, kAXValueAttribute) as? String
    }

    static func selected(_ f: AXUIElement) -> String { get(f, kAXSelectedTextAttribute) as? String ?? "" }
    /// Selects exactly these words, in the field with the cursor or else in another one, and reads the selection back.
    static func select(_ words: String, which: Int, pid: pid_t, fields: [AXUIElement], pressed: AXUIElement?) throws -> AXUIElement? {
        let focused = element(application(pid), kAXFocusedUIElementAttribute)
        let all = ([focused].compactMap { $0 } + fields.filter { f in focused.map { !CFEqual($0, f) } ?? true }).filter { textRoles.contains(string($0, kAXRoleAttribute) ?? "") && string($0, kAXSubroleAttribute) != "AXSecureTextField" }
        let texts = all.map { get($0, kAXValueAttribute) as? String ?? "" }
        // The same words in two fields: a guess could change the wrong one.
        let sure = pressed.map { p in focused.map { CFEqual($0, p) } ?? false } ?? false
        if !sure, texts.filter({ !Passage.all(words, in: $0).isEmpty }).count > 1 { throw ActionError("those words are in more than one field; press the right field first, then select") }
        for i in Passage.order(words, texts, cursorInFirst: focused.map { f in all.first.map { CFEqual($0, f) } ?? false } ?? false) {
            let f = all[i], text = texts[i]
            guard let goal = Passage.find(words, which: which, in: text) else { continue }
            if get(f, kAXFocusedAttribute) as? Bool != true, !Work.focus(f, pid) { continue }
            let want = (text as NSString).substring(with: goal)
            var at = goal.location
            // Over several lines, web pages only understand markers.
            for _ in 0..<(want.contains(where: \.isNewline) ? 1 : 3) {
                let old = selected(f)
                if Passage.same(old, want), Passage.all(want, in: text).count == 1 { return f }
                var r = CFRange(location: at, length: goal.length)
                guard let v = AXValueCreate(.cfRange, &r), AXUIElementSetAttributeValue(f, kAXSelectedTextRangeAttribute as CFString, v) == .success else { break }
                var got = ""
                for _ in 0..<15 { got = selected(f); if Passage.same(got, want) { return f }; usleep(10_000) }
                // Some editors count empty lines differently. See where it landed and shift by that much.
                guard got != old, got.count > 2, let there = Passage.all(got, in: text).min(by: { abs($0.location - at) < abs($1.location - at) }), there.location != goal.location else { break }
                at += goal.location - there.location
                if at < 0 { break }
            }
            if selectMarked(words, which: which, in: f, want: want) { return f }
        }
        return nil
    }
    /// The same by text markers, which web pages need once the words run over several lines.
    private static func selectMarked(_ words: String, which: Int, in f: AXUIElement, want: String) -> Bool {
        func ask(_ a: String, _ p: AnyObject) -> AnyObject? { var v: CFTypeRef?; return AXUIElementCopyParameterizedAttributeValue(f, a as CFString, p, &v) == .success ? v : nil }
        var pieces: [(e: AXUIElement, at: Int, n: Int)] = [], all = "", stack = [f], i = 0
        while let x = stack.popLast(), i < 3000 {
            i += 1
            if string(x, kAXRoleAttribute) == "AXStaticText" { let t = string(x, kAXValueAttribute) ?? ""; pieces.append((x, all.utf16.count, t.utf16.count)); all += t; continue }
            if let kids = get(x, kAXChildrenAttribute) as? [AXUIElement] { stack.append(contentsOf: kids.reversed()) }
        }
        guard let goal = Passage.find(words, which: which, in: all),
              let first = pieces.first(where: { goal.location < $0.at + $0.n }), let last = pieces.first(where: { goal.upperBound <= $0.at + $0.n }) else { return false }
        func mark(_ p: (e: AXUIElement, at: Int, n: Int), _ offset: Int) -> AXTextMarker? {
            guard let r = ask("AXTextMarkerRangeForUIElement", p.e), CFGetTypeID(r) == AXTextMarkerRangeGetTypeID() else { return nil }
            // From whichever end is nearer: each step is a question to the app. A marker is one visible character, an emoji being one too.
            let range = r as! AXTextMarkerRange, inside = (all as NSString).substring(with: NSRange(location: p.at, length: p.n)) as NSString
            let before = inside.substring(to: offset).count, after = inside.substring(from: offset).count, back = after < before
            var m = back ? AXTextMarkerRangeCopyEndMarker(range) : AXTextMarkerRangeCopyStartMarker(range)
            for _ in 0..<min(before, after) {
                guard let n = ask(back ? "AXPreviousTextMarkerForTextMarker" : "AXNextTextMarkerForTextMarker", m), CFGetTypeID(n) == AXTextMarkerGetTypeID() else { return nil }
                m = n as! AXTextMarker
            }
            return m
        }
        guard let a = mark(first, goal.location - first.at), let b = mark(last, goal.upperBound - last.at),
              AXUIElementSetAttributeValue(f, "AXSelectedTextMarkerRange" as CFString, AXTextMarkerRangeCreate(nil, a, b)) == .success else { return false }
        // A busy Mac takes a while; giving up early means doing it all again.
        for _ in 0..<70 { if Passage.same(selected(f), want) { return true }; usleep(10_000) }
        return false
    }

    static func focusContext(_ pid: pid_t, bundleID: String?) -> GateContext {
        let app = application(pid)
        guard let f = element(app, kAXFocusedUIElementAttribute) else {
            return GateContext(secureField: IsSecureEventInputEnabled(), bundleID: bundleID)
        }
        let secure = string(f, kAXSubroleAttribute) == "AXSecureTextField"
        var label: String?
        if !textRoles.contains(string(f, kAXRoleAttribute) ?? "") {
            label = name(f)
        }
        // Return also presses a dialog's default button.
        if label == nil, let w = element(app, kAXFocusedWindowAttribute), let b = element(w, kAXDefaultButtonAttribute) {
            label = string(b, kAXTitleAttribute)
        }
        return GateContext(label: label, secureField: secure, bundleID: bundleID, dialog: dialog(around: f))
    }
}
