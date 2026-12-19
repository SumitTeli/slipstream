import CoreGraphics
import Foundation

public enum MouseButton: String, Sendable { case left, right, middle }
public enum ScrollDirection: String, Sendable { case up, down, left, right }

/// One thing the agent can do. Points are in screenshot pixels.
public enum Action: Equatable, Sendable {
    case screenshot
    case zoom(CGRect)
    case click(MouseButton, count: Int, at: CGPoint?, modifiers: [String])
    case drag(from: CGPoint, to: CGPoint, modifiers: [String])
    /// The mouse held down through every point, as a hand draws: for canvases in pages and drawing apps.
    case stroke([CGPoint])
    /// The Mac's output volume, 0 to 100. The volume keys differ by keyboard and some have none.
    case volume(Int)
    case move(CGPoint)
    case mouseDown
    case mouseUp
    case cursorPosition
    case scroll(ScrollDirection, amount: Int, at: CGPoint?, modifiers: [String])
    case type(String)
    /// All at once, through the clipboard. Drawing apps turn diagram text into real shapes this way.
    case paste(String)
    /// Exactly these words in a field, so that formatting, deleting or typing touches nothing else. 0 is the last place they occur.
    case select(String, which: Int)
    case key(String, times: Int)
    case holdKey(String, seconds: Double)
    case wait(Double)
    case openApp(String)
    case openURL(String, app: String?)
    case quitApp(String)
    case makeFolder(String)
    /// A text file with everything in it. Never replaces a file without asking.
    case writeFile(String, text: String)
    /// A path, or just a name to look for, optionally in a certain app.
    case openFile(String, app: String?)
    /// Bring one already open window to the front, on whichever screen it is.
    case raise(pid: Int32, app: String, title: String)
    /// Like openURL, but in the browser tab already in front.
    case visit(String)
    case closeWindow
    /// The front window onto another screen: left, middle, right, next, or a number from the left.
    case moveWindow(String)
    /// The front browser window with every tab in it. Command-Shift-T brings it back.
    case closeTabs
    /// Every window of one app, or of all apps when nil. The apps stay open.
    case closeWindows(app: String?)
    case pressElement(Int)
    /// This part of the screen onto the clipboard, as a picture to paste.
    case copyPicture(CGRect)

    /// Observing never changes anything on the Mac.
    public var isReadOnly: Bool {
        switch self {
        case .screenshot, .zoom, .cursorPosition, .wait: return true
        default: return false
        }
    }

    public var isStroke: Bool { if case .stroke = self { return true }; return false }

    public var summary: String {
        switch self {
        case .screenshot: return "Look at the screen"
        case .zoom: return "Look closer"
        case .click(let b, let n, _, _): return n > 1 ? "\(n)x click" : (b == .left ? "Click" : "\(b.rawValue.capitalized) click")
        case .drag: return "Drag"
        case .stroke: return "Draw"
        case .volume(let v): return "Volume \(v)%"
        case .move: return "Move pointer"
        case .mouseDown: return "Mouse down"
        case .mouseUp: return "Mouse up"
        case .cursorPosition: return "Read pointer position"
        case .scroll(let d, _, _, _): return "Scroll \(d.rawValue)"
        case .paste: return "Paste"
        case .select(let t, _): return "Select \u{201C}\(t.prefix(40))\u{201D}"
        case .type(let t): return "Type \(t.count) characters"
        case .key(let k, _): return "Press \(k)"
        case .holdKey(let k, _): return "Hold \(k)"
        case .wait: return "Wait"
        case .copyPicture: return "Copy that part as a picture"
        case .openApp(let a): return "Open \(a)"
        case .quitApp(let a): return "Close \(a)"
        case .makeFolder(let p): return "Make folder \((p as NSString).lastPathComponent)"
        case .writeFile(let p, _): return "Write \((p as NSString).lastPathComponent)"
        case .openFile(let p, _): return "Open \((p as NSString).lastPathComponent)"
        case .raise(_, let app, _): return "Go to \(app)"
        case .closeWindow: return "Close this window"
        case .moveWindow(let to): return "Move window to \(to) screen"
        case .closeTabs: return "Close all tabs"
        case .closeWindows(let a): return a.map { "Close \($0) windows" } ?? "Close all windows"
        case .openURL(let u, _), .visit(let u): return "Open \(URL(string: u)?.host() ?? "page")"
        case .pressElement(let id): return "Press element \(id)"
        }
    }
}

public struct ActionError: Error, CustomStringConvertible, Equatable {
    public let description: String
    public init(_ d: String) { description = d }
}

public enum ActionParser {
    /// Model output is untrusted: every field is checked before anything runs.
    public static func parse(toolset: String?, name: String, input: [String: Any]) throws -> Action {
        if toolset == nil {
            switch name {
            // Plain mouse and keyboard tools. Measured against the built-in set: as quick at best, far quicker at worst, and more clicks on target.
            case "click":
                let n = input["count"] == nil ? 1 : try int(input, "count", 1...3)
                guard let b = MouseButton(rawValue: input["button"] as? String ?? "left") else { throw ActionError("button must be left or right") }
                return .click(b, count: n, at: CGPoint(x: try number(input, "x"), y: try number(input, "y")), modifiers: [])
            case "drag":
                return .drag(from: CGPoint(x: try number(input, "x1"), y: try number(input, "y1")), to: CGPoint(x: try number(input, "x2"), y: try number(input, "y2")), modifiers: [])
            case "set_volume": return .volume(try int(input, "percent", 0...100))
            case "stroke":
                // A flat list x, y, x, y: shortest for the model to write.
                guard let a = input["points"] as? [Any], a.count >= 4, a.count % 2 == 0, a.count <= 400 else { throw ActionError("points must be 2 to 200 pairs of x, y") }
                let n = try a.map { v -> Double in
                    guard let d = double(v), d >= 0, d < 100_000 else { throw ActionError("points are out of range") }
                    return d
                }
                return .stroke(stride(from: 0, to: n.count, by: 2).map { CGPoint(x: n[$0], y: n[$0 + 1]) })
            case "paste_text": return .paste(Plain.visible(try string(input, "text", max: 60_000)))
            case "select_text": return .select(try string(input, "text", max: 20_000), which: input["which"] == nil ? 1 : try int(input, "which", 0...500))
            case "type_text": return .type(Plain.visible(try string(input, "text", max: 20_000)))
            case "press_keys": return .key(try string(input, "keys", max: 60), times: input["times"] == nil ? 1 : try int(input, "times", 1...100))
            case "scroll":
                guard let d = ScrollDirection(rawValue: input["direction"] as? String ?? "") else { throw ActionError("Bad scroll direction") }
                return .scroll(d, amount: input["amount"] == nil ? 5 : try int(input, "amount", 1...100), at: CGPoint(x: try number(input, "x"), y: try number(input, "y")), modifiers: [])
            case "zoom":
                let r = CGRect(x: try number(input, "x1"), y: try number(input, "y1"), width: try number(input, "x2") - number(input, "x1"), height: try number(input, "y2") - number(input, "y1"))
                guard r.size.width > 0, r.size.height > 0 else { throw ActionError("zoom region is empty") }
                return .zoom(r)
            case "copy_picture":
                let r = CGRect(x: try number(input, "x1"), y: try number(input, "y1"), width: try number(input, "x2") - number(input, "x1"), height: try number(input, "y2") - number(input, "y1"))
                // Smaller than this is a slip, not a picture.
                guard r.minX >= 0, r.minY >= 0, r.size.width >= 8, r.size.height >= 8 else { throw ActionError("copy_picture needs x1, y1 above and left of x2, y2, at least 8 apart") }
                return .copyPicture(r)
            case "open_app": return .openApp(try string(input, "name", max: 120))
            case "make_folder": return .makeFolder(try string(input, "path", max: 400))
            case "write_file":
                let text = input["text"] as? String ?? ""
                guard text.utf8.count <= 400_000 else { throw ActionError("text is too long") }
                return .writeFile(try string(input, "path", max: 400), text: text)
            case "open_file": return .openFile(try string(input, "path", max: 400), app: (input["app"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(80)) })
            case "quit_app": return .quitApp(try string(input, "name", max: 120))
            case "open_url":
                let s = try string(input, "url", max: 2000)
                guard let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased()), u.host()?.isEmpty == false else {
                    throw ActionError("url must be a full http or https address")
                }
                // Links made to look like another site: "paypal.com@evil.com", hidden direction marks, backslashes, encoded line ends.
                let low = s.lowercased()
                if u.user != nil || u.password != nil || s.contains("\\") || s.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format })
                    || ["%00", "%0a", "%0d", "%e2%80%ae", "%e2%80%ab", "%e2%81%a6", "%e2%81%a7"].contains(where: low.contains) {
                    throw ActionError("that address is disguised as another one, so it was not opened")
                }
                return .openURL(s, app: nil)
            case "press_element": return .pressElement(try int(input, "id", 1...100_000))
            case "move_window":
                let to = try string(input, "to", max: 20).lowercased().replacingOccurrences(of: " screen", with: "").trimmingCharacters(in: .whitespaces)
                guard ["left", "middle", "right", "next", "previous"].contains(to) || (Int(to).map { (1...8).contains($0) } ?? false) else { throw ActionError("move_window needs left, middle, right, next, previous or a screen number") }
                return .moveWindow(to)
            default: throw ActionError("Unknown tool \(name)")
            }
        }
        guard toolset == "computer" else { throw ActionError("Unknown toolset \(toolset ?? "")") }
        let mods = try modifiers(input)
        switch name {
        case "screenshot": return .screenshot
        case "zoom":
            let r = try numbers(input, "region", 4)
            guard r[2] > r[0], r[3] > r[1] else { throw ActionError("zoom region is empty") }
            return .zoom(CGRect(x: r[0], y: r[1], width: r[2] - r[0], height: r[3] - r[1]))
        case "left_click": return .click(.left, count: 1, at: try optionalPoint(input), modifiers: mods)
        case "right_click": return .click(.right, count: 1, at: try optionalPoint(input), modifiers: mods)
        case "middle_click": return .click(.middle, count: 1, at: try optionalPoint(input), modifiers: mods)
        case "double_click": return .click(.left, count: 2, at: try optionalPoint(input), modifiers: mods)
        case "triple_click": return .click(.left, count: 3, at: try optionalPoint(input), modifiers: mods)
        case "left_click_drag":
            return .drag(from: try point(input, "start_coordinate"), to: try point(input, "coordinate"), modifiers: mods)
        case "mouse_move": return .move(try point(input, "coordinate"))
        case "left_mouse_down": return .mouseDown
        case "left_mouse_up": return .mouseUp
        case "cursor_position": return .cursorPosition
        case "scroll":
            guard let d = ScrollDirection(rawValue: try string(input, "scroll_direction", max: 10)) else {
                throw ActionError("Bad scroll_direction")
            }
            return .scroll(d, amount: try int(input, "scroll_amount", 0...100), at: try optionalPoint(input), modifiers: mods)
        case "type": return .type(Plain.visible(try string(input, "text", max: 20_000)))
        case "key":
            let times = input["repeat"] == nil ? 1 : try int(input, "repeat", 1...100)
            return .key(try string(input, "text", max: 60), times: times)
        case "hold_key": return .holdKey(try string(input, "text", max: 60), seconds: try seconds(input))
        case "wait": return .wait(try seconds(input))
        default: throw ActionError("Unsupported action \(name)")
        }
    }

    static func string(_ i: [String: Any], _ k: String, max: Int) throws -> String {
        guard let s = i[k] as? String, !s.isEmpty else { throw ActionError("Missing \(k)") }
        guard s.count <= max else { throw ActionError("\(k) is too long") }
        return s
    }
    static func double(_ v: Any) -> Double? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }
    static func int(_ i: [String: Any], _ k: String, _ r: ClosedRange<Int>) throws -> Int {
        guard let v = i[k], let d = double(v), d >= Double(r.lowerBound), d <= Double(r.upperBound) else {
            throw ActionError("\(k) must be \(r.lowerBound)-\(r.upperBound)")
        }
        return Int(d.rounded())
    }
    static func number(_ i: [String: Any], _ k: String) throws -> Double {
        guard let v = i[k], let d = double(v), d >= 0, d < 100_000 else { throw ActionError("\(k) is missing or out of range") }
        return d
    }
    static func seconds(_ i: [String: Any]) throws -> Double {
        guard let v = i["duration"], let d = double(v), d >= 0, d <= 300 else { throw ActionError("duration must be 0-300") }
        return min(d, 30)
    }
    static func numbers(_ i: [String: Any], _ k: String, _ n: Int) throws -> [Double] {
        guard let a = i[k] as? [Any], a.count == n else { throw ActionError("\(k) must have \(n) numbers") }
        return try a.map {
            guard let d = double($0), d >= 0, d < 100_000 else { throw ActionError("\(k) is out of range") }
            return d
        }
    }
    static func point(_ i: [String: Any], _ k: String) throws -> CGPoint {
        let a = try numbers(i, k, 2)
        return CGPoint(x: a[0], y: a[1])
    }
    static func optionalPoint(_ i: [String: Any]) throws -> CGPoint? {
        i["coordinate"] == nil || i["coordinate"] is NSNull ? nil : try point(i, "coordinate")
    }
    static func modifiers(_ i: [String: Any]) throws -> [String] {
        // For type/key/hold_key, `text` is the payload, checked separately.
        guard let t = i["text"] as? String, i["coordinate"] != nil || i["scroll_direction"] != nil else { return [] }
        return t.split(separator: "+").map { $0.lowercased() }
    }
}
