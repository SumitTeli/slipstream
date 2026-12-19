import AppKit
import SlipstreamCore
import SwiftUI

// Adapted from Freefall (MIT): ShortcutRecorder.swift and the talk shortcut rows of its Settings. See THIRD_PARTY.md.

/// Shows a shortcut and records a new one: press Change, then the keys. Esc cancels.
/// One macOS already uses is refused with the reason; a soft conflict is kept with a warning.
struct ShortcutRecorder: View {
    var current: Chord?
    /// The other Slipstream shortcuts: a new one must differ from each.
    var others: [Chord] = []
    var clearable = false
    var onSet: (Chord?) -> Void
    @State private var recording = false
    @State private var monitor: Any?
    @State private var problem: ShortcutConflict?

    private var shown: ShortcutConflict? { problem ?? current.flatMap { ShortcutRules.conflict($0, others: others, inputSourceHeld: MacKeys.holdsInputSwitch($0)) } }
    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Keycap(text: recording ? "Press the keys\u{2026}" : current?.display ?? "Off", live: recording)
                Button(recording ? "Cancel" : "Change\u{2026}") { recording ? stop() : start() }
                if clearable, current != nil, !recording { Button("Turn Off") { problem = nil; onSet(nil) } }
            }
            if let p = shown {
                Text(p.message).font(.caption).foregroundStyle(p.blocking ? Color.red : Color.orange)
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 300, alignment: .trailing)
            }
        }
        .onDisappear { stop() }
    }
    private func start() {
        problem = nil; recording = true
        NotificationCenter.default.post(name: .recordingShortcut, object: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let c = Chord(keyCode: e.keyCode, modifiers: Chord.modifiers(fromFlags: UInt64(e.modifierFlags.rawValue)))
            if c.keyCode == Chord.escape, c.modifiers.isEmpty { stop(); return nil }
            let conflict = ShortcutRules.conflict(c, others: others, inputSourceHeld: MacKeys.holdsInputSwitch(c))
            problem = conflict
            if !(conflict?.blocking ?? false) { onSet(c) }
            stop()
            return nil  // the recorded keys go nowhere else
        }
    }
    private func stop() {
        if recording { NotificationCenter.default.post(name: .recordingShortcut, object: false) }
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}

struct Keycap: View {
    var text: String
    var live = false
    var body: some View {
        Text(text).font(.system(.body).weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 4).frame(minWidth: 64)
            .background(RoundedRectangle(cornerRadius: 7).fill(Style.card))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(live ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: live ? 1.5 : 1))
            .accessibilityLabel(text)
    }
}

/// The keys, taking over, notes and notice, as one block in Settings.
struct ControlsSection: View {
    @AppStorage private var talkStored: String
    @AppStorage private var backupStored: String
    @AppStorage private var toleranceStored: String
    @AppStorage private var pageText: Bool
    @State private var choosingCombo = false
    @State private var notes = false
    @State private var notice = false
    /// `store` is the app's settings; pictures of the window use their own.
    init(store: UserDefaults = Settings.store) {
        _talkStored = AppStorage(wrappedValue: TalkKey.standard.stored, "talkKey", store: store)
        _backupStored = AppStorage(wrappedValue: BackupKey.stored(.defaultBackup), "backupKey", store: store)
        _toleranceStored = AppStorage(wrappedValue: Tolerance.standard.rawValue, "tolerance", store: store)
        _pageText = AppStorage(wrappedValue: true, "pageText", store: store)
    }

    private var talk: TalkKey { TalkKey(stored: talkStored) }
    private var backup: Chord? { BackupKey.parse(backupStored) }
    private var pick: Binding<String> {
        Binding(get: { choosingCombo || talk.chord != nil ? "combo" : talk.stored },
                set: { v in if v == "combo" { choosingCombo = true } else { choosingCombo = false; talkStored = v } })
    }
    var body: some View {
        Section("Keys and control") {
            Picker("Hold to talk", selection: pick) {
                ForEach(TalkKey.all, id: \.stored) { Text($0.title).tag($0.stored) }
                Text("A combination of my own\u{2026}").tag("combo")
            }
            if pick.wrappedValue == "combo" {
                LabeledContent("Combination") {
                    ShortcutRecorder(current: talk.chord, others: backup.map { [$0] } ?? []) { c in
                        if let c { talkStored = TalkKey.chord(c).stored; choosingCombo = false }
                    }
                }
            }
            Group {
                if let w = talk.conflict(backup: backup, inputSourceHeld: talk.chord.map(MacKeys.holdsInputSwitch) ?? false), pick.wrappedValue != "combo" {
                    Text(w.message).foregroundStyle(.orange)
                } else {
                    Text(talk.canDoubleTap || pick.wrappedValue != "combo" ? "Hold it while you talk, or double-tap it to keep listening. If your Alt key does not work as Option, leave this on any right-hand key." : "Hold it while you talk.")
                        .foregroundStyle(.secondary)
                }
            }.font(.caption).fixedSize(horizontal: false, vertical: true)

            LabeledContent("Backup shortcut") {
                ShortcutRecorder(current: backup, others: talk.chord.map { [$0] } ?? [], clearable: true) { c in backupStored = BackupKey.stored(c) }
            }
            HStack {
                Text("Works without any permission. Hold it to talk.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if backupStored != BackupKey.stored(.defaultBackup) { Button("Use \(Chord.defaultBackup.display)") { backupStored = BackupKey.stored(.defaultBackup) }.controlSize(.small) }
            }

            Picker("Stop when I take over", selection: $toleranceStored) {
                ForEach(Tolerance.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }.pickerStyle(.segmented)
            Text(Tolerance(stored: toleranceStored).note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            Button("Notes for each app\u{2026}") { notes = true }
            Button("What Slipstream sends\u{2026}") { notice = true }
        }
        .sheet(isPresented: $notes) { AppNotesView(done: { notes = false }) }
        .sheet(isPresented: $notice) {
            VStack(spacing: 0) {
                NoticeView(pageText: pageText)
                HStack { Spacer(); Button("Done") { notice = false }.keyboardShortcut(.defaultAction) }.padding([.horizontal, .bottom], 24)
            }
        }
    }
}
