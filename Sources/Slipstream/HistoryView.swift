import AppKit
import SlipstreamCore
import SwiftUI

// Adapted from Freefall (MIT): the list with search, day groups and detail of HistoryView, and the answer card of ShareView. See THIRD_PARTY.md.

/// The saved requests. Kept only while the history setting is on, scrubbed, at most 200.
@MainActor @Observable final class HistoryBook {
    static let shared = HistoryBook()
    private(set) var entries: [JournalEntry]
    private let url: URL?
    nonisolated static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Slipstream/history.json")
    /// `url` nil keeps nothing on disk (pictures of the window use that).
    init(url: URL? = HistoryBook.file, entries: [JournalEntry]? = nil) {
        self.url = url
        self.entries = entries ?? url.map(Journal.load) ?? []
    }
    /// What came of a request that began at `start` (the clock the app uses everywhere). Does nothing while the setting is off.
    func record(_ asked: String, _ answer: String, since start: Double, _ outcome: JournalEntry.Outcome) {
        guard Settings.history else { return }
        let took = max(0, now() - start)
        guard let e = Journal.entry(asked: asked, answer: answer, started: Date().addingTimeInterval(-took), seconds: took, outcome: outcome) else { return }
        entries = Journal.adding(e, to: entries)
        save()
    }
    func delete(_ id: String) { entries = Journal.removing(id, from: entries); save() }
    func deleteAll() { entries = []; save() }
    private func save() { if let url { Journal.save(entries, to: url) } }
}

struct HistoryView: View {
    var book: HistoryBook
    var runAgain: (String) -> Void = { _ in }
    var openSettings: () -> Void = {}
    var on = Settings.history
    @State private var query = ""
    @State private var selection: String?
    @State private var sure = false
    @State private var copied = false

    private var visible: [JournalEntry] { Journal.filter(book.entries, matching: query) }
    private var shown: JournalEntry? { Journal.shown(from: book.entries, matching: query, selection: selection) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 270)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 780, height: 520)
        .confirmationDialog("Delete all \(book.entries.count) requests from this list?", isPresented: $sure) {
            Button("Delete All", role: .destructive) { book.deleteAll(); selection = nil }
        } message: { Text("This cannot be undone.") }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search requests and answers", text: $query).textFieldStyle(.plain)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear search") }
            }
            .padding(8).background(Style.card, in: RoundedRectangle(cornerRadius: 8)).padding(12)
            if visible.isEmpty {
                Spacer()
                Text(book.entries.isEmpty ? "Nothing here yet" : "No matches").foregroundStyle(.secondary)
                Spacer()
            } else {
                List(selection: Binding(get: { shown?.id }, set: { selection = $0 })) {
                    ForEach(Journal.groups(visible), id: \.title) { g in
                        Section(g.title) { ForEach(g.items) { row($0).tag($0.id) } }
                    }
                }.listStyle(.sidebar)
            }
            Divider()
            HStack {
                Text("\(book.entries.count) of \(Journal.cap) kept").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Delete All\u{2026}") { sure = true }.disabled(book.entries.isEmpty).controlSize(.small)
            }.padding(10)
        }
    }

    private func row(_ e: JournalEntry) -> some View {
        HStack(spacing: 8) {
            Self.badge(e.outcome)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.asked).lineLimit(1)
                Text(e.started.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine).accessibilityLabel("\(e.asked), \(e.outcome.words), \(e.started.formatted(date: .omitted, time: .shortened))")
    }
    static func badge(_ o: JournalEntry.Outcome) -> some View {
        Image(systemName: o == .worked ? "checkmark.circle.fill" : o == .failed ? "exclamationmark.triangle.fill" : "stop.circle.fill")
            .foregroundStyle(o == .worked ? Color.green : o == .failed ? Color.orange : Color.secondary).frame(width: 18)
    }

    @ViewBuilder private var detail: some View {
        if let e = shown {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(e.asked).font(.title3.weight(.semibold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Self.badge(e.outcome)
                            Text("\(e.outcome.words) \u{00B7} \(Self.day(e.started)) \u{00B7} took \(Journal.duration(e.seconds))").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if !e.answer.isEmpty {
                        Text(e.answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                            .background(Style.card, in: RoundedRectangle(cornerRadius: Style.radius))
                    }
                    HStack(spacing: 8) {
                        Button { copy(e) } label: { Label(copied ? "Copied" : "Copy Answer", systemImage: copied ? "checkmark" : "doc.on.doc") }.disabled(e.answer.isEmpty)
                        Button { runAgain(e.asked) } label: { Label("Run Again", systemImage: "arrow.clockwise") }
                        Spacer()
                        Button(role: .destructive) { selection = nil; book.delete(e.id) } label: { Label("Delete", systemImage: "trash") }
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 34)).foregroundStyle(.tertiary)
                if !on {
                    Text("History is off").font(.headline)
                    Text("Turn on \u{201C}Keep a history of my requests\u{201D} in Settings and your next requests will be listed here. They stay on this Mac.").multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 320)
                    Button("Open Settings\u{2026}") { openSettings() }
                } else {
                    Text(book.entries.isEmpty ? "No requests yet" : "Nothing selected").font(.headline)
                    Text(book.entries.isEmpty ? "What you ask, and how it went, will be listed here. Passwords and keys are never kept." : "Pick a request on the left.").multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 320)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func copy(_ e: JournalEntry) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(e.answer, forType: .string)
        copied = true
        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
    }
    static func day(_ d: Date) -> String {
        let cal = Calendar.current, t = d.formatted(date: .omitted, time: .shortened)
        return cal.isDateInToday(d) ? "today \(t)" : cal.isDateInYesterday(d) ? "yesterday \(t)" : d.formatted(.dateTime.day().month(.abbreviated)) + " \(t)"
    }
}

/// One History window, brought back to the front if it is already open.
@MainActor final class HistoryWindow {
    static let shared = HistoryWindow()
    private var window: NSWindow?
    func show(runAgain: @escaping (String) -> Void, openSettings: @escaping () -> Void) {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(book: .shared, runAgain: runAgain, openSettings: openSettings, on: Settings.history)))
            w.title = "Slipstream History"; w.styleMask = [.titled, .closable, .miniaturizable]; w.isReleasedWhenClosed = false
            w.center(); window = w
        }
        // The setting may have changed since: rebuild so the empty message is right.
        if let host = window?.contentViewController as? NSHostingController<HistoryView> {
            host.rootView = HistoryView(book: .shared, runAgain: runAgain, openSettings: openSettings, on: Settings.history)
        }
        NSApp.activate(); window?.makeKeyAndOrderFront(nil)
    }
}
