import AppKit
import SlipstreamCore
import SwiftUI

/// Settings that live only in memory, so pictures of the windows never read or write the real ones.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    init(_ v: [String: Any] = [:]) { super.init(suiteName: "slipstream.shots.memory")!; values = v }
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}

/// Draws the new windows into PNG files without showing anything: `Slipstream shots <folder>`.
@MainActor func shots(_ folder: String) {
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    _ = NSApplication.shared
    func render<V: View>(_ name: String, _ view: V, width: CGFloat? = nil, height: CGFloat? = nil, dark: Bool) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let fit = host.fittingSize
        let size = NSSize(width: width ?? max(fit.width, 100), height: height ?? max(fit.height, 40))
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))  // lists fill in on the next turn
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("no bitmap for \(name)"); return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let path = "\(folder)/\(name)\(dark ? "-dark" : "").png"
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print(path)
    }
    let day = Date()
    func e(_ asked: String, _ answer: String, _ ago: Double, _ took: Double, _ o: JournalEntry.Outcome) -> JournalEntry {
        JournalEntry(asked: asked, answer: answer, started: day.addingTimeInterval(-ago), seconds: took, outcome: o)
    }
    let sample = [
        e("Which Airbnb in Pune is cheapest for next weekend?", "The cheapest is a one-bedroom in Koregaon Park at $278 for both nights, 4.8 stars. Two others are under $300, but they are further from the centre.", 600, 6.2, .worked),
        e("Open Safari and search for flights to Mumbai", "Searched for flights to Mumbai", 3_000, 2.1, .worked),
        e("Reply to Sam and say I will be late", "Typed, not sent", 7_200, 9.8, .worked),
        e("Close all my Chrome windows", "Stopped, because you took over", 20_000, 1.4, .stopped),
        e("Play some jazz on SoundCloud", "That page did not load. Try again in a moment.", 90_000, 14.5, .failed),
        e("Make a folder called Receipts on the Desktop", "Receipts folder", 200_000, 1.1, .worked),
    ]
    let notes = try! { var n = AppNotes(); try n.add("Sign emails with \u{201C}Best, Sam\u{201D}", to: "Mail"); try n.add("Never use the Reply All button", to: "Mail"); try n.add("Use private windows", to: "Safari"); return n }()
    for dark in [false, true] {
        render("history", HistoryView(book: HistoryBook(url: nil, entries: sample), on: true), width: 780, height: 520, dark: dark)
        render("history-empty", HistoryView(book: HistoryBook(url: nil, entries: []), on: true), width: 780, height: 520, dark: dark)
        render("history-off", HistoryView(book: HistoryBook(url: nil, entries: []), on: false), width: 780, height: 520, dark: dark)
        render("notice", NoticeView(decide: { _ in }), dark: dark)
        render("notice-groq", NoticeView(to: "Groq", decide: { _ in }), dark: dark)
        render("settings", SettingsView(), width: 480, height: 1250, dark: dark)
        render("notes", AppNotesView.preview(notes, app: "Mail", line: "Keep replies short"), dark: dark)
        render("notes-empty", AppNotesView.preview(AppNotes()), dark: dark)
        for (name, vals) in [("keys", [String: Any]()), ("keys-combo", ["talkKey": TalkKey.chord(Chord(keyCode: 40, modifiers: [.option, .cmd])).stored, "tolerance": "relaxed"]),
                             ("keys-fn", ["talkKey": "fn", "backupKey": "none"])] {
            render(name, Form { ControlsSection(store: MemoryDefaults(vals)) }.formStyle(.grouped).frame(width: 460), width: 460, height: 560, dark: dark)
        }
        for t in [TalkKey.anyRight, .rightCommand, .fn, .chord(Chord(keyCode: 49, modifiers: [.control, .shift]))] {
            let m = Model(); m.showHint = true; m.talkHint = t.hint; m.over = true
            let back = LinearGradient(colors: [.white, Color(red: 0.72, green: 0.78, blue: 0.84), Color(red: 0.12, green: 0.15, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
            let view = PillView(m: m).frame(width: 400).fixedSize(horizontal: false, vertical: true).padding(20).background(back).environment(\.colorScheme, .light)
            let r = ImageRenderer(content: view); r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                let path = "\(folder)/pill-\(t.stored.replacingOccurrences(of: ":", with: "-"))\(dark ? "-dark" : "").png"
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)); print(path)
            }
        }
        render("menu-icons", HStack(spacing: 28) {
            ForEach([Activity.idle, .listening, .working], id: \.label) { a in
                VStack(spacing: 8) {
                    Image(systemName: a.symbol).font(.system(size: 26)).frame(height: 32)
                    Text(a.label).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(24), dark: dark)
    }
    exit(0)
}
