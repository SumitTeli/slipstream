import SwiftUI
import SlipstreamCore

/// Settings rows for choosing which AI answers: provider, key, models, the address for Custom, and a Test button.
struct ProviderSettings: View {
    var saved: () -> Void = {}
    @AppStorage("provider", store: Settings.store) private var id = "claude"
    @AppStorage("baseURL.custom", store: Settings.store) private var customBase = ""
    @State private var key = ""
    @State private var note = ""
    @State private var listed: [String] = []
    @State private var listNote = ""
    @State private var result = ""
    @State private var testing = false
    @State private var refresh = 0
    private var p: Provider { Providers.named(id) }

    var body: some View {
        Group {
            Picker("AI", selection: $id) { ForEach(Providers.all) { Text($0.name).tag($0.id) } }
                .onChange(of: id) { _, _ in key = ""; result = ""; listed = []; note = keyNote(); if Settings.hasKey() { saved() } }
            if p.id == "custom" {
                TextField("Address", text: $customBase, prompt: Text("https://your-server.example/v1"))
                if let why = Providers.problem(with: Providers.normalize(customBase)), !customBase.isEmpty { Text(why).font(.caption).foregroundStyle(.red) }
            }
            if p.takesKey {
                SecureField(p.isClaude ? "Claude API key" : "\(p.name) key" + (p.needsKey ? "" : " (if it wants one)"), text: $key)
                HStack {
                    Button("Save key") {
                        let ok = Settings.saveKey(key.trimmingCharacters(in: .whitespacesAndNewlines), for: p)
                        note = ok ? "Saved in your Keychain." : "Could not save the key."
                        key = ""
                        if ok { saved(); refresh += 1 }
                    }.disabled(key.isEmpty)
                    Text(note.isEmpty ? keyNote() : note).foregroundStyle(.secondary)
                }
                if !p.keyPage.isEmpty { Text("Get a key at \(p.keyPage)").font(.caption).foregroundStyle(.secondary) }
            } else if p.isPlan {
                Text(ChatGPTPlan.explainer).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Runs on this Mac: no key, and nothing leaves it.").font(.caption).foregroundStyle(.secondary)
            }
            if p.isClaude {
                Picker("Model", selection: Binding(get: { Settings.model }, set: { Settings.store.set($0, forKey: "model") })) { ForEach(Settings.models, id: \.self) { Text($0) } }
            } else {
                modelRow("Main model", fast: false)
                modelRow("Fast model (planning and glances)", fast: true)
                if !listNote.isEmpty { Text(listNote).font(.caption).foregroundStyle(.secondary) }
            }
            HStack {
                Button(testing ? "Testing..." : "Test") { test() }.disabled(testing)
                Text(result).foregroundStyle(.secondary).lineLimit(3)
            }
        }
        .task(id: "\(id)|\(customBase)|\(refresh)") { await load() }
    }

    private func keyNote() -> String { !p.needsKey && !Settings.stored(p) ? "" : Settings.stored(p) ? "A key is saved." : "No key saved yet." }

    /// A pick list once the provider has answered; before that, or when it will not list models, a box to type the name.
    @ViewBuilder private func modelRow(_ title: String, fast: Bool) -> some View {
        let k = Settings.modelKey(p, fast: fast)
        let current = Binding(get: { Settings.chosen(p, fast: fast) }, set: { Settings.store.set($0, forKey: k) })
        if listed.isEmpty {
            TextField(title, text: current, prompt: Text("Type a model name"))
        } else {
            Picker(title, selection: current) {
                if !listed.contains(current.wrappedValue) { Text(current.wrappedValue.isEmpty ? "Choose..." : current.wrappedValue).tag(current.wrappedValue) }
                ForEach(listed, id: \.self) { Text($0).tag($0) }
            }
        }
    }

    /// GET {base}/models. Off the main thread: reading the key can make macOS ask.
    private func load() async {
        let p = p
        listNote = ""
        if p.isPlan {
            do {
                let m = try await Codex.shared.models()
                if p.id == id { listed = ["default"] + m }
            } catch { if p.id == id { listed = []; listNote = "\(error)" } }
            return
        }
        guard !p.isClaude, p.needsKey ? Settings.stored(p) : true else { listed = []; return }
        guard let url = Providers.chatURL(Settings.base(p)).flatMap({ URL(string: $0.absoluteString.replacingOccurrences(of: "/chat/completions", with: "/models")) }) else { listed = []; return }
        let found: [String]? = await Task.detached {
            var r = URLRequest(url: url)
            r.timeoutInterval = 10
            if let k = Settings.apiKey(p), !k.isEmpty { r.setValue("Bearer " + k, forHTTPHeaderField: "authorization") }
            for (h, v) in p.headers { r.setValue(v, forHTTPHeaderField: h) }
            let s = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
            guard let (d, resp) = try? await s.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return Providers.modelIDs(from: d)
        }.value
        guard p.id == id else { return }
        listed = found ?? []
        if found == nil { listNote = p.isLocal ? "Could not reach \(p.name). Is it running?" : "Could not fetch the model list; type the name instead." }
        else if found?.isEmpty == true { listNote = "The server lists no models." }
    }

    private func test() {
        let p = p
        testing = true; result = ""
        Task.detached {
            let out: String
            if let why = Settings.base(p).isEmpty && p.id == "custom" ? "Type the address first." : nil { out = why }
            else if Settings.fastModel.isEmpty { out = "Pick a model first." }
            else if let k = Settings.apiKey(p) {
                do {
                    let r = try await Claude().ping(key: k)
                    out = String(format: "Works: %@ answered \"%@\" in %.1f seconds.", Settings.fastModel, String(r.text.prefix(40)), r.seconds)
                } catch { out = "Failed: \(error)" }
            } else { out = "Save a key first." }
            await MainActor.run { result = out; testing = false }
        }
    }
}
