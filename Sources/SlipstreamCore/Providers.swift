import Foundation

// Choose-your-AI, pure part. Adapted from Freefall (MIT): its provider list and base URLs, the
// per-vendor switches for thinking, the base-URL safety rules and the SSE edge cases are ported here.
// Freefall only streams text; the tool-call and picture translation below is new.
// Everything above Claude.send keeps speaking Anthropic Messages, and this file converts both ways.

public struct Provider: Sendable, Equatable, Identifiable {
    /// How the vendor wants "think less" written.
    public enum Thinking: Sendable { case none, effort, ollama, deepseek }
    public let id: String
    public let name: String
    public let base: String
    public let needsKey: Bool
    /// Models are left empty when no official page confirmed an id: the user picks from the fetched list.
    public let fast: String
    public let smart: String
    public let keyPage: String
    /// Environment variable that supplies the key in tests, never another provider's.
    public let keyEnv: String
    public let thinking: Thinking
    /// OpenAI renamed the limit; everyone else still reads max_tokens.
    public let limitName: String
    public var headers: [String: String] = [:]
    /// Gemini rejects schema fields it does not know.
    public var plainSchemas = false
    /// The most pictures one request may carry, where there is a limit. Older ones are left out first.
    public var maxPictures: Int? { id == "groq" ? 3 : nil }
    /// A key field is shown (the custom server may or may not want one).
    public var takesKey: Bool { needsKey || id == "custom" }
    public var isClaude: Bool { id == "claude" }
    public var isPlan: Bool { id == ChatGPTPlan.id }
    public var isLocal: Bool { id == "ollama" || id == "lmstudio" }
}

public enum Providers {
    public static let claude = Provider(id: "claude", name: "Claude", base: "https://api.anthropic.com/v1", needsKey: true, fast: "claude-haiku-5-5", smart: "claude-haiku-5-5",
                                        keyPage: "console.anthropic.com/settings/keys", keyEnv: "ANTHROPIC_API_KEY", thinking: .none, limitName: "max_tokens")
    // Ids checked against each vendor's own docs (OpenAI models page, Gemini models page, Groq tool-use and vision pages, DeepSeek quick start).
    public static let all: [Provider] = [
        claude,
        Provider(id: "openai", name: "OpenAI", base: "https://api.openai.com/v1", needsKey: true, fast: "gpt-6-luna", smart: "gpt-6.3-astra",
                 keyPage: "platform.openai.com/api-keys", keyEnv: "OPENAI_API_KEY", thinking: .effort, limitName: "max_completion_tokens"),
        // The user's own Codex picks the model unless they choose one.
        Provider(id: ChatGPTPlan.id, name: "ChatGPT plan (no key)", base: "", needsKey: false, fast: "default", smart: "default",
                 keyPage: "", keyEnv: "SLIPSTREAM_NO_KEY", thinking: .none, limitName: "max_tokens"),
        Provider(id: "gemini", name: "Google Gemini", base: "https://generativelanguage.googleapis.com/v1beta/openai", needsKey: true, fast: "gemini-3.5-flash-lite", smart: "gemini-3.6-flash",
                 keyPage: "aistudio.google.com/apikey", keyEnv: "GEMINI_API_KEY", thinking: .effort, limitName: "max_tokens", plainSchemas: true),
        // Groq lists two models that take pictures; only this one is generally available.
        Provider(id: "groq", name: "Groq", base: "https://api.groq.com/openai/v1", needsKey: true, fast: "qwen/qwen3.8-27b", smart: "qwen/qwen3.8-27b",
                 keyPage: "console.groq.com/keys", keyEnv: "GROQ_API_KEY", thinking: .none, limitName: "max_tokens"),
        Provider(id: "openrouter", name: "OpenRouter", base: "https://openrouter.ai/api/v1", needsKey: true, fast: "google/gemini-3.5-flash-lite", smart: "google/gemini-3.6-flash",
                 keyPage: "openrouter.ai/keys", keyEnv: "OPENROUTER_API_KEY", thinking: .none, limitName: "max_tokens", headers: ["X-Title": "Slipstream"]),
        // deepseek-v4-pro reads no pictures, so the flash model serves both lanes.
        Provider(id: "deepseek", name: "DeepSeek", base: "https://api.deepseek.com", needsKey: true, fast: "deepseek-flash", smart: "deepseek-flash",
                 keyPage: "platform.deepseek.com/api_keys", keyEnv: "DEEPSEEK_API_KEY", thinking: .deepseek, limitName: "max_tokens"),
        Provider(id: "ollama", name: "Ollama (on this Mac)", base: "http://localhost:11434/v1", needsKey: false, fast: "", smart: "",
                 keyPage: "", keyEnv: "OLLAMA_API_KEY", thinking: .ollama, limitName: "max_tokens"),
        Provider(id: "lmstudio", name: "LM Studio (on this Mac)", base: "http://localhost:1234/v1", needsKey: false, fast: "", smart: "",
                 keyPage: "", keyEnv: "LMSTUDIO_API_KEY", thinking: .none, limitName: "max_tokens"),
        Provider(id: "custom", name: "Custom (your own address)", base: "", needsKey: false, fast: "", smart: "",
                 keyPage: "", keyEnv: "SLIPSTREAM_CUSTOM_API_KEY", thinking: .none, limitName: "max_tokens"),
    ]
    public static func named(_ id: String?) -> Provider { all.first { $0.id == id } ?? claude }

    // MARK: addresses

    /// Cleans what a person pastes: spaces, a trailing slash, or the whole chat address.
    public static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        if t.hasSuffix("/chat/completions") { t.removeLast(17) }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }
    static func loopback(_ host: String) -> Bool { ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host.lowercased()) }
    /// Nil when the address is safe to send a key and screenshots to; otherwise the reason, in plain words.
    /// Ported from Freefall's check_base_url: no credentials in the address, and plain http only to this Mac.
    public static func problem(with base: String) -> String? {
        guard !base.isEmpty else { return "Type the address of your server first." }
        guard let u = URLComponents(string: base), let host = u.host, !host.isEmpty, let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return "The address must start with https:// or http://"
        }
        if u.user != nil || u.password != nil || base.contains("@") { return "The address must not contain a name or password." }
        if scheme == "http", !loopback(host) { return "Use https:// for another computer: plain http would send your key and screen unprotected." }
        return nil
    }
    /// A model on this Mac (Ollama, LM Studio) can take minutes to load and answer, so it gets far longer than a hosted one.
    public static func isLoopback(_ address: String) -> Bool {
        guard let h = URL(string: address)?.host?.lowercased() else { return false }
        if h == "localhost" || h == "::1" || h == "[::1]" { return true }
        let parts = h.split(separator: ".")
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { UInt8($0) != nil }
    }
    public static let localTimeout: Double = 300
    /// The chat address for a provider, nil when its base is not acceptable.
    public static func chatURL(_ base: String) -> URL? {
        let b = normalize(base)
        return problem(with: b) == nil ? URL(string: b + "/chat/completions") : nil
    }

    // MARK: model lists

    /// Ids from a GET /models answer: OpenAI style {"data":[{"id"}]}, Gemini's "models/" prefix removed, Ollama's {"models":[{"name"}]}.
    /// Models that cannot chat are left out, unless that would leave nothing.
    public static func modelIDs(from data: Data) -> [String] {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        let rows = (o["data"] as? [[String: Any]]) ?? (o["models"] as? [[String: Any]]) ?? []
        var ids = rows.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }.map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
        var seen = Set<String>()
        ids = ids.filter { seen.insert($0).inserted }.sorted()
        let other = ["embed", "whisper", "tts", "moderation", "dall-e", "image", "audio", "realtime", "transcribe", "guard", "rerank"]
        let chat = ids.filter { id in !other.contains { id.lowercased().contains($0) } }
        return chat.isEmpty ? ids : chat
    }

    // MARK: request

    static func text(_ any: Any?) -> String {
        if let s = any as? String { return s }
        return (any as? [[String: Any]] ?? []).compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n\n")
    }
    static func picture(_ b: [String: Any]) -> [String: Any]? {
        guard let s = b["source"] as? [String: Any] else { return nil }
        if let u = s["url"] as? String { return ["type": "image_url", "image_url": ["url": u]] }
        guard let d = s["data"] as? String else { return nil }
        return ["type": "image_url", "image_url": ["url": "data:\(s["media_type"] as? String ?? "image/jpeg");base64,\(d)"]]
    }
    static func strip(_ v: Any) -> Any {
        if var d = v as? [String: Any] { d["additionalProperties"] = nil; return d.mapValues(strip) }
        if let a = v as? [Any] { return a.map(strip) }
        return v
    }
    static func json(_ o: Any) -> String {
        guard JSONSerialization.isValidJSONObject(o), let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }

    /// One Anthropic message as chat-completions messages.
    static func convert(_ m: [String: Any]) -> [[String: Any]] {
        let role = m["role"] as? String ?? "user"
        guard let blocks = m["content"] as? [[String: Any]] else { return [["role": role, "content": m["content"] as? String ?? ""]] }
        if role == "assistant" {
            let words = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            let calls: [[String: Any]] = blocks.compactMap { b in
                guard b["type"] as? String == "tool_use", let id = b["id"] as? String, let name = b["name"] as? String else { return nil }
                return ["id": id, "type": "function", "function": ["name": name, "arguments": json(b["input"] ?? [String: Any]())] as [String: Any]]
            }
            // Thinking blocks are dropped. A turn with nothing else would be an empty message, which servers refuse.
            if words.isEmpty && calls.isEmpty { return [] }
            var a: [String: Any] = ["role": "assistant"]
            if !words.isEmpty || calls.isEmpty { a["content"] = words }
            if !calls.isEmpty { a["tool_calls"] = calls }
            return [a]
        }
        var out: [[String: Any]] = [], pictures: [[String: Any]] = [], rest: [[String: Any]] = []
        for b in blocks {
            switch b["type"] as? String {
            case "tool_result":
                let inner = b["content"] as? [[String: Any]] ?? []
                var words = text(b["content"])
                let shots = inner.filter { $0["type"] as? String == "image" }.compactMap(picture)
                if b["is_error"] as? Bool == true { words = "Error: " + words }
                if words.isEmpty { words = shots.isEmpty ? "OK" : "(the picture follows)" }
                out.append(["role": "tool", "tool_call_id": b["tool_use_id"] as? String ?? "", "content": words])
                // A tool message cannot carry a picture, so it comes as a user message right after all the tool messages.
                if !shots.isEmpty { pictures.append(["type": "text", "text": "Picture from tool result \(b["tool_use_id"] as? String ?? ""):"]); pictures += shots }
            case "text": if let t = b["text"] as? String, !t.isEmpty { rest.append(["type": "text", "text": t]) }
            case "image": if let p = picture(b) { rest.append(p) }
            default: break
            }
        }
        let parts = pictures + rest
        if parts.isEmpty { return out }
        if parts.allSatisfy({ $0["type"] as? String == "text" }) { out.append(["role": "user", "content": parts.compactMap { $0["text"] as? String }.joined(separator: "\n")]) } else { out.append(["role": "user", "content": parts]) }
        return out
    }

    /// An Anthropic Messages request as a chat-completions request. `reasoning: false` leaves the vendor's thinking switches out.
    static func newest(_ n: Int, of msgs: [[String: Any]]) -> [[String: Any]] {
        var left = n
        return Array(msgs.reversed().map { m -> [String: Any] in
            guard let parts = m["content"] as? [[String: Any]] else { return m }
            var m = m
            m["content"] = Array(parts.reversed().map { x -> [String: Any] in
                guard x["type"] as? String == "image_url" else { return x }
                left -= 1
                return left >= 0 ? x : ["type": "text", "text": "(an earlier picture of the screen)"]
            }.reversed())
            return m
        }.reversed())
    }
    public static func translate(_ b: [String: Any], for p: Provider, reasoning: Bool = true) -> [String: Any] {
        var out: [String: Any] = ["model": b["model"] as? String ?? "", "stream": true, "stream_options": ["include_usage": true]]
        var msgs: [[String: Any]] = []
        let system = text(b["system"])
        if !system.isEmpty { msgs.append(["role": "system", "content": system]) }
        for m in b["messages"] as? [[String: Any]] ?? [] { msgs += convert(m) }
        out["messages"] = p.maxPictures.map { newest($0, of: msgs) } ?? msgs
        let tools: [[String: Any]] = (b["tools"] as? [[String: Any]] ?? []).compactMap { t in
            guard let name = t["name"] as? String, t["type"] == nil || t["type"] as? String == "custom" else { return nil }
            let schema = t["input_schema"] ?? ["type": "object", "properties": [String: Any]()] as [String: Any]
            return ["type": "function", "function": ["name": name, "description": t["description"] as? String ?? "", "parameters": p.plainSchemas ? strip(schema) : schema] as [String: Any]]
        }
        if !tools.isEmpty {
            out["tools"] = tools
            switch (b["tool_choice"] as? [String: Any])?["type"] as? String {
            case "any": out["tool_choice"] = "required"
            case "none": out["tool_choice"] = "none"
            case "tool": if let n = (b["tool_choice"] as? [String: Any])?["name"] as? String { out["tool_choice"] = ["type": "function", "function": ["name": n]] as [String: Any] }
            default: break
            }
        }
        // Replies are short. Some servers refuse a limit above their own, so the ask is kept modest.
        if let n = b["max_tokens"] as? Int {
            // Freefall: a model that thinks spends the limit on thinking first, so a short reply limit comes back empty without room on top.
            let room = reasoning && p.thinking == .effort ? 2048 : 0
            out[p.limitName] = p.id == "openai" ? n + room : min(n + room, 8192)
        }
        if let t = b["temperature"] as? Double { out["temperature"] = t }
        if reasoning {
            let off = (b["thinking"] as? [String: Any])?["type"] as? String == "disabled"
            let e = (b["output_config"] as? [String: Any])?["effort"] as? String
            switch p.thinking {
            // Freefall: OpenRouter's default models think unless told not to, which slows every quick step. A model that must think answers 400 and is retried without this.
            case .none: if p.id == "openrouter", off || e == nil || e == "low" { out["reasoning"] = ["enabled": false] }
            // "low" is the least every vendor's current models accept, "none" is not.
            case .effort: if off || e != nil { out["reasoning_effort"] = off ? "low" : e }
            // Freefall: Ollama reads reasoning_effort on /v1 and think on /api, and ignores what it does not know.
            case .ollama: if off || e == nil || e == "low" { out["reasoning_effort"] = "none"; out["think"] = false } else { out["reasoning_effort"] = e }
            // Freefall: DeepSeek thinks by default and can spend the whole limit before it answers.
            case .deepseek: if off || e == nil || e == "low" { out["thinking"] = ["type": "disabled"] }
            }
        }
        return out
    }
}

/// Splits a chat-completions event stream into complete JSON texts, with "[DONE]" as its own item.
/// Handles what Freefall's SSE tests protect: an object cut over several data lines, comments, objects without
/// blank lines between them, a broken line that must not hide the next one, a last event with no closing blank line.
public struct SSEData {
    private var pending: [String] = []
    public init() {}
    static func complete(_ s: String) -> Bool { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil }
    /// True when the text is the start of an object or array that has not closed yet.
    static func unfinished(_ s: String) -> Bool {
        guard let f = s.first, f == "{" || f == "[" else { return false }
        var depth = 0, inString = false, escaped = false
        for c in s {
            if inString { if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }; continue }
            if c == "\"" { inString = true } else if c == "{" || c == "[" { depth += 1 } else if c == "}" || c == "]" { depth -= 1 }
        }
        return depth > 0 || inString
    }
    public mutating func feed(_ line: String) -> [String] {
        if line.isEmpty {
            defer { pending = [] }
            let raw = pending.joined(separator: "\n")
            return !raw.isEmpty && Self.complete(raw) ? [raw] : []
        }
        guard line.hasPrefix("data:") else { return [] } // comments and event names
        let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if data == "[DONE]" { pending = []; return ["[DONE]"] }
        if data.isEmpty { return [] }
        if !pending.isEmpty {
            pending.append(data)
            let raw = pending.joined(separator: "\n")
            if Self.complete(raw) { pending = []; return [raw] }
            return []
        }
        if Self.complete(data) { return [data] }
        if Self.unfinished(data) { pending = [data] }
        return []
    }
    /// At the end of the stream the last event counts even without its blank line.
    public mutating func flush() -> [String] {
        defer { pending = [] }
        let raw = pending.joined(separator: "\n")
        return !raw.isEmpty && Self.complete(raw) ? [raw] : []
    }
}

/// Turns chat-completions chunks into the Anthropic stream events MessageAssembler reads.
/// A tool call is closed as soon as it is complete, so it can run while the rest of the reply streams.
public final class Translator {
    private struct Call { var id: String; var given: Bool; var name = ""; var args = ""; var held = ""; var block: Int?; var open = false }
    private var started = false, closed = false, sawDone = false, hadChunk = false
    private var next = 0
    private var textBlock: Int?
    private var calls: [Call] = []
    private var slot: [Int: Int] = [:]
    private var reason: String?
    private var usage: [String: Any] = [:]
    private let model: String
    public init(model: String = "") { self.model = model }

    private func event(_ o: [String: Any]) -> Data { Data(Providers.json(o).utf8) }
    private func begin(_ out: inout [Data]) {
        guard !started else { return }
        started = true
        out.append(event(["type": "message_start", "message": ["id": "msg_compat", "type": "message", "role": "assistant", "model": model, "content": [Any](), "usage": ["input_tokens": 0, "output_tokens": 0]] as [String: Any]]))
    }
    private func closeText(_ out: inout [Data]) {
        guard let b = textBlock else { return }
        textBlock = nil
        out.append(event(["type": "content_block_stop", "index": b]))
    }
    private func close(_ i: Int, _ out: inout [Data]) {
        guard calls[i].open, let b = calls[i].block else { return }
        calls[i].open = false
        out.append(event(["type": "content_block_stop", "index": b]))
    }
    private func fail(_ message: String) -> [Data] {
        closed = true
        return [event(["type": "error", "error": ["type": "api_error", "message": message]])]
    }
    private func errorText(_ e: Any) -> String {
        if let s = e as? String { return s }
        if let d = e as? [String: Any] { return (d["message"] as? String) ?? (d["error"] as? String) ?? "The server reported an error" }
        return "The server reported an error"
    }

    public func feed(_ data: Data) -> [Data] {
        guard !closed else { return [] }
        let raw = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if raw == "[DONE]" { sawDone = true; return finish() }
        var parsed = try? JSONSerialization.jsonObject(with: data)
        if let a = parsed as? [Any] { parsed = a.first } // Gemini wraps its errors in a list
        guard let o = parsed as? [String: Any] else { return [] }
        hadChunk = true
        if let e = o["error"], !(e is NSNull) { return fail(errorText(e)) }
        var out: [Data] = []
        begin(&out)
        if let u = o["usage"] as? [String: Any] {
            let prompt = u["prompt_tokens"] as? Int ?? 0, cached = (u["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? 0
            usage = ["input_tokens": max(prompt - cached, 0), "output_tokens": u["completion_tokens"] as? Int ?? 0]
            if cached > 0 { usage["cache_read_input_tokens"] = cached }
        }
        guard let choice = (o["choices"] as? [[String: Any]])?.first(where: { ($0["index"] as? Int ?? 0) == 0 }) else { return out }
        // reasoning and reasoning_content are ignored on purpose. A server that ignored stream: true sends a whole "message".
        let delta = (choice["delta"] as? [String: Any]) ?? (choice["message"] as? [String: Any]) ?? [:]
        var words = ""
        if let s = delta["content"] as? String { words = s } else if let parts = delta["content"] as? [[String: Any]] { words = parts.compactMap { $0["text"] as? String }.joined() }
        if let r = delta["refusal"] as? String { words += r }
        if !words.isEmpty {
            if textBlock == nil {
                textBlock = next; next += 1
                out.append(event(["type": "content_block_start", "index": textBlock ?? 0, "content_block": ["type": "text", "text": ""]]))
            }
            out.append(event(["type": "content_block_delta", "index": textBlock ?? 0, "delta": ["type": "text_delta", "text": words]]))
        }
        for (pos, t) in (delta["tool_calls"] as? [[String: Any]] ?? []).enumerated() { call(t, pos, &out) }
        if let r = choice["finish_reason"] as? String, !r.isEmpty {
            reason = r
            // Blocks close now, so tools can run before the usage chunk arrives.
            closeText(&out)
            for i in calls.indices { close(i, &out) }
        }
        return out
    }

    private func call(_ t: [String: Any], _ pos: Int, _ out: inout [Data]) {
        let index = t["index"] as? Int ?? pos
        let f = t["function"] as? [String: Any] ?? [:]
        let id = t["id"] as? String ?? "", name = f["name"] as? String ?? ""
        var args = ""
        if let s = f["arguments"] as? String { args = s } else if let d = f["arguments"] as? [String: Any] { args = Providers.json(d) } // some servers send an object
        var i = 0
        var same = false
        if let s = slot[index] {
            let c = calls[s]
            // A server that sends each call whole at one index starts another call with a new id, or with a new name once the last was whole.
            let newID = !id.isEmpty && c.given && c.id != id
            let newCall = !name.isEmpty && !c.name.isEmpty && !c.args.isEmpty && SSEData.complete(c.args)
            same = !newID && !newCall
            i = s
        }
        if same {
            if !calls[i].given, !id.isEmpty, calls[i].block == nil { calls[i].id = id; calls[i].given = true }
        } else {
            calls.append(Call(id: id.isEmpty ? "call_\(calls.count + 1)_\(UInt32.random(in: 0...99999))" : id, given: !id.isEmpty))
            i = calls.count - 1
            slot[index] = i
            // Earlier calls whose arguments are already whole are finished.
            for j in calls.indices where j != i && calls[j].open && SSEData.complete(calls[j].args) { close(j, &out) }
        }
        if calls[i].name.isEmpty && !name.isEmpty { calls[i].name = name }
        if calls[i].block == nil {
            calls[i].held += args
            guard !calls[i].name.isEmpty else { return } // arguments before the name wait for it
            closeText(&out)
            let b = next; next += 1
            calls[i].block = b; calls[i].open = true
            out.append(event(["type": "content_block_start", "index": b, "content_block": ["type": "tool_use", "id": calls[i].id, "name": calls[i].name, "input": [String: Any]()]]))
            args = calls[i].held; calls[i].held = ""
            calls[i].args = args
            if !args.isEmpty { out.append(event(["type": "content_block_delta", "index": b, "delta": ["type": "input_json_delta", "partial_json": args]])) }
            return
        }
        guard calls[i].open, let b = calls[i].block, !args.isEmpty else { return }
        calls[i].args += args
        out.append(event(["type": "content_block_delta", "index": b, "delta": ["type": "input_json_delta", "partial_json": args]]))
    }

    /// Call when the stream ends, with or without [DONE]. Safe to call again.
    public func finish() -> [Data] {
        guard !closed else { return [] }
        if !hadChunk && !sawDone { return fail("The server sent nothing") }
        // No reason and no [DONE]: the connection broke, so say so instead of passing off half a reply.
        if reason == nil && !sawDone { return fail("The reply was cut off") }
        var out: [Data] = []
        begin(&out)
        closeText(&out)
        for i in calls.indices { close(i, &out) }
        closed = true
        let tools = calls.contains { $0.block != nil }
        var stop = tools ? "tool_use" : "end_turn"
        if reason == "length" { stop = "max_tokens" } else if reason == "content_filter" { stop = "refusal" }
        let delta: [String: Any] = ["stop_reason": stop, "stop_sequence": NSNull()]
        let used: [String: Any] = usage.isEmpty ? ["output_tokens": 0] : usage
        out.append(event(["type": "message_delta", "delta": delta, "usage": used]))
        out.append(event(["type": "message_stop"]))
        return out
    }
}
