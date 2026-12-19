import AppKit
import SlipstreamCore
import SwiftUI

// Adapted from Freefall (MIT): the first-run disclosure screen (ShareView, DisclosureView). See THIRD_PARTY.md.

/// The first-run notice, in plain words: what leaves the Mac, to whom, and that the voice stays.
struct NoticeView: View {
    var pageText = Settings.pageText
    var to = Agreement.recipient
    /// Nil when it is only being read again.
    var decide: ((Bool) -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(decide == nil ? "What Slipstream sends" : Disclosure.title).font(.title2.weight(.semibold))
                Text(Disclosure.intro(to)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                let items = Disclosure.items(pageText: pageText, to: to)
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: Self.symbol(item.heading)).font(.system(size: 15)).frame(width: 22).foregroundStyle(item.heading == "Your voice" ? Color.green : Color.accentColor).padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.heading).font(.headline)
                            Text(item.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 10).accessibilityElement(children: .combine)
                    if i < items.count - 1 { Divider() }
                }
            }
            .padding(.horizontal, 14).background(Style.card, in: RoundedRectangle(cornerRadius: Style.radius))
            Text(Disclosure.footer).font(.callout).foregroundStyle(.secondary)
            if let decide {
                HStack {
                    Spacer()
                    Button(Disclosure.decline) { decide(false) }.keyboardShortcut(.cancelAction)
                    Button(Disclosure.accept) { decide(true) }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24).frame(width: 520)
    }
    static func symbol(_ heading: String) -> String {
        switch heading { case "Words": return "text.bubble"; case "Screen text": return "text.alignleft"; case "Pictures": return "photo"; case "Web pages": return "globe"; default: return "mic.fill" }
    }
}

/// One window for the notice. Closing it counts as "Not now".
@MainActor final class NoticeWindow: NSObject, NSWindowDelegate {
    static let shared = NoticeWindow()
    private var window: NSWindow?
    private var decided = false
    func show() {
        if let w = window { NSApp.activate(); w.makeKeyAndOrderFront(nil); return }
        decided = false
        let w = NSWindow(contentViewController: NSHostingController(rootView: NoticeView(decide: { [weak self] ok in self?.finish(ok) })))
        w.title = "Slipstream"; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.delegate = self
        w.level = .floating; w.center()
        window = w
        NSApp.activate(); w.makeKeyAndOrderFront(nil)
    }
    private func finish(_ ok: Bool) {
        decided = true
        if ok { Agreement.consent.accept() } else { Agreement.consent.decline() }
        window?.close()
    }
    func windowWillClose(_ n: Notification) {
        if !decided { Agreement.consent.decline() }
        window = nil
    }
    /// Opens the notice when it is still needed and not already showing.
    func showIfNeeded() { if !Agreement.consent.isAccepted { show() } }
}
