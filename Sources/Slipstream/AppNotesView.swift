import AppKit
import SlipstreamCore
import SwiftUI

// Adapted from Freefall (MIT): AppNotesModel and its Settings editor. See THIRD_PARTY.md.

/// Reads and writes the notes file; a damaged file is shown as such and never overwritten.
@MainActor @Observable final class NotesModel {
    private(set) var notes = AppNotes()
    private(set) var broken = false
    var message: String?
    let url: URL
    init(url: URL = AppNotes.location, notes: AppNotes? = nil) {
        self.url = url
        if let notes { self.notes = notes } else { reload() }
    }
    func reload() {
        switch AppNotes.load(url) { case .notes(let n): notes = n; broken = false; case .none: notes = AppNotes(); broken = false; case .broken: notes = AppNotes(); broken = true }
    }
    func add(_ line: String, to app: String) -> Bool {
        var next = notes
        do { try next.add(line, to: app); try next.save(to: url); notes = next; message = nil; return true } catch { message = "\(error)"; return false }
    }
    func remove(_ line: String, from app: String) { change { $0.remove(line: line, from: app) } }
    func removeApp(_ app: String) { change { $0.removeApp(app) } }
    private func change(_ f: (inout AppNotes) -> Void) {
        var next = notes; f(&next)
        do { try next.save(to: url); notes = next; message = nil } catch { message = "\(error)" }
    }
}

struct AppNotesView: View {
    var done: () -> Void
    @State private var model = NotesModel()
    @State private var app = ""
    @State private var line = ""
    var running = AppNotesView.runningApps()
    private var left: Int { AppNotes.maxChars - line.count }

    static func runningApps() -> [String] {
        AppNotes.choices(running: NSWorkspace.shared.runningApplications.map { ($0.localizedName, $0.activationPolicy == .regular) }, own: "Slipstream")
    }
    var body: some View { content(model: model) }

    func content(model: NotesModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Notes for each app").font(.title3.weight(.semibold))
                Text("Slipstream reads an app\u{2019}s notes only while that app is in front. They are sent to \(Agreement.recipient) with your requests then, and never change what Slipstream asks you to confirm.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if model.broken {
                Label("The notes file cannot be read, so nothing is shown or changed. Fix or delete app-notes.json in Slipstream\u{2019}s folder.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if model.notes.apps.isEmpty { Text("No notes yet. For example, in Mail: \u{201C}Sign emails with Best, Sam\u{201D}.").foregroundStyle(.secondary).padding(.vertical, 8) }
                    ForEach(model.notes.names, id: \.self) { name in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text(name).font(.headline)
                                Spacer()
                                Button("Remove App Notes", role: .destructive) { model.removeApp(name) }.buttonStyle(.borderless).font(.caption)
                            }.padding(.bottom, 6)
                            ForEach(model.notes.lines(for: name), id: \.self) { l in
                                HStack(alignment: .top) {
                                    Text(l).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                    Spacer(minLength: 8)
                                    Button { model.remove(l, from: name) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).accessibilityLabel("Remove note: \(l)")
                                }.padding(.vertical, 4)
                                Divider()
                            }
                        }.padding(12).background(Style.card, in: RoundedRectangle(cornerRadius: Style.radius))
                    }
                }
            }.frame(height: 190)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("App", text: $app, prompt: Text("App name, as the Mac shows it"))
                    Menu("Running apps") { ForEach(running, id: \.self) { n in Button(n) { app = n } } }.fixedSize().disabled(running.isEmpty)
                }
                HStack {
                    TextField("Note", text: $line, prompt: Text("One short note, in your own words")).onSubmit(add)
                    Text("\(left)").font(.caption.monospacedDigit()).foregroundStyle(left < 0 ? Color.red : Color.secondary).frame(width: 30, alignment: .trailing)
                    Button("Add") { add() }.disabled(app.trimmingCharacters(in: .whitespaces).isEmpty || line.trimmingCharacters(in: .whitespaces).isEmpty || model.broken)
                }
                Text(model.message ?? "Up to \(AppNotes.maxApps) apps, \(AppNotes.maxLines) notes each.").font(.caption).foregroundStyle(model.message == nil ? Color.secondary : Color.red)
            }
            HStack { Spacer(); Button("Done") { done() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 500)
    }
    private func add() { if model.add(line, to: app) { line = "" } }

    /// For pictures of the window with sample notes.
    static func preview(_ notes: AppNotes, app: String = "", line: String = "") -> AppNotesView {
        var v = AppNotesView(done: {}, running: ["Finder", "Mail", "Safari"])
        v._model = State(initialValue: NotesModel(url: FileManager.default.temporaryDirectory.appendingPathComponent("unused-notes.json"), notes: notes))
        v._app = State(initialValue: app); v._line = State(initialValue: line)
        return v
    }
}
