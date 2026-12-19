import AppKit
import ApplicationServices
import os
import SlipstreamCore

// Working behind the user's back follows Freefall's background mode (Executor.swift, EventPoster.swift).
// MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.

/// Which app a task works in. Normally that is simply the one in front. In the background it is bound to one app,
/// and clicks and keys go straight to that app: the pointer stays with the user, and so does the keyboard.
enum Work {
    private static let state = OSAllocatedUnfairLock<(behind: Bool, pid: pid_t?)>(initialState: (false, nil))
    static var behind: Bool { state.withLock { $0.behind } }
    static var pid: pid_t? { state.withLock { $0.behind ? $0.pid : nil } }
    static func begin(behind: Bool) {
        let start = ProcessInfo.processInfo.environment["SLIPSTREAM_WORK_PID"].flatMap { pid_t($0) } ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        state.withLock { $0 = (behind, start) }
    }
    static func end() { state.withLock { $0 = (false, nil) } }
    /// The task moved on to another app.
    static func move(to pid: pid_t) { state.withLock { if $0.behind { $0.pid = pid } } }

    /// Only the window being worked in is in the picture: always in the background, otherwise if the user wants it so.
    static var scope: pid_t? { behind || Settings.onlyApp ? Agent.front?.processIdentifier : nil }

    /// The window of `pid` under a point, or its first one. Events sent to an app skip the system's own search for it.
    static func window(_ pid: pid_t, at p: CGPoint) -> Int64? {
        let rows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid }
        func frame(_ w: [String: Any]) -> CGRect { (w[kCGWindowBounds as String] as? [String: CGFloat]).map { CGRect(x: $0["X"] ?? 0, y: $0["Y"] ?? 0, width: $0["Width"] ?? 0, height: $0["Height"] ?? 0) } ?? .zero }
        let hit = rows.first { frame($0).contains(p) } ?? rows.first { $0[kCGWindowLayer as String] as? Int == 0 }
        return (hit?[kCGWindowNumber as String] as? NSNumber)?.int64Value
    }

    /// A click without a pointer: press the control there, or put the cursor in the field.
    static func press(at p: CGPoint, in pid: pid_t) -> Bool {
        var cur = AX.at(p)
        for _ in 0..<4 {
            guard let e = cur else { return false }
            let role = AX.string(e, kAXRoleAttribute) ?? ""
            if AX.textRoles.contains(role) { return focus(e, pid) }
            var names: CFArray?
            if role != "AXWebArea", role != "AXWindow", AXUIElementCopyActionNames(e, &names) == .success, (names as? [String])?.contains(kAXPressAction) == true {
                let r = AXUIElementPerformAction(e, kAXPressAction as CFString)
                return r == .success || r == .cannotComplete
            }
            cur = AX.element(e, kAXParentAttribute)
        }
        return false
    }
    static func focus(_ e: AXUIElement, _ pid: pid_t) -> Bool {
        guard AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { return false }
        let end = now() + 0.3
        while now() < end { if AX.get(e, kAXFocusedAttribute) as? Bool == true { return true }; usleep(10_000) }
        return AX.inTextField(pid)
    }
    /// Puts text at the cursor of the focused field, and reads it back. False means nothing was changed, so keys may be tried.
    static func insert(_ text: String, in pid: pid_t) -> Bool {
        guard let f = AX.element(AX.application(pid), kAXFocusedUIElementAttribute), AX.textRoles.contains(AX.string(f, kAXRoleAttribute) ?? ""), AX.string(f, kAXSubroleAttribute) != "AXSecureTextField" else { return false }
        // Browsers say yes to replacing a selection this way and then do nothing. Keys replace it properly.
        guard AX.selected(f).isEmpty else { return false }
        let before = AX.get(f, kAXValueAttribute) as? String ?? ""
        func landed(_ more: Bool) -> Bool {
            for i in 0...20 {
                if let after = AX.get(f, kAXValueAttribute) as? String, Inserted.check(text, before: before, after: after, more: more) { return true }
                if i < 20 { usleep(10_000) }
            }
            return false
        }
        func settable(_ a: String) -> Bool { var ok: DarwinBoolean = false; return AXUIElementIsAttributeSettable(f, a as CFString, &ok) == .success && ok.boolValue }
        if settable(kAXSelectedTextAttribute), AXUIElementSetAttributeValue(f, kAXSelectedTextAttribute as CFString, text as CFString) == .success, landed(false) { return true }
        // An empty web field may say it holds one line break.
        let next = ["\n", "\r\n"].contains(before) ? text : before + text
        return settable(kAXValueAttribute) && AXUIElementSetAttributeValue(f, kAXValueAttribute as CFString, next as CFString) == .success && landed(true)
    }
}
