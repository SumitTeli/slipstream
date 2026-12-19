import Foundation

// Using a ChatGPT plan instead of an API key, pure part. Where to look for Codex, whom to trust, what is switched off in it and how it is proved
// come from Freefall (src/freefall/providers/chatgpt.py, app/Sources/FreefallCore/ChatGPTPlan.swift). MIT License, Copyright (c) 2026 Freefall contributors.
// See THIRD_PARTY.md. Handing over our own tools in one call, and the conversation as one message, is new.

/// The user's own Codex command line tool, signed in with ChatGPT, answers instead of a paid API. Slipstream never installs it and never opens its sign-in files.
public enum ChatGPTPlan {
    public static let id = "chatgpt"
    public static let explainer = "Uses your ChatGPT plan through the Codex tool you signed in with. No key, no extra cost; Slipstream never reads your sign-in."
    public static let installHint = "Codex was not found. Install it from developers.openai.com/codex, then run codex login in Terminal"
    public static let signInHint = "Codex is not signed in with ChatGPT. Run codex login in Terminal and choose ChatGPT"

    // MARK: finding it

    public static func candidateDirectories(home: String, nvmBins: [String] = []) -> [String] {
        ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.cargo/bin"] + nvmBins.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    }
    /// Absolute folders only. An empty, relative or current-folder entry could run a planted file.
    public static func pathDirectories(_ path: String?, cwd: String?) -> [String] {
        let here = cwd.map { ($0 as NSString).standardizingPath }
        return (path ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") && ($0 as NSString).standardizingPath != here }
    }
    /// The first trusted one. An explicit choice is the only one tried.
    public static func find(path: String?, home: String, explicit: String? = nil, nvmBins: [String] = [], cwd: String? = FileManager.default.currentDirectoryPath, isTrusted: (String) -> Bool) -> String? {
        if let explicit, !explicit.trimmingCharacters(in: .whitespaces).isEmpty { return explicit.hasPrefix("/") && isTrusted(explicit) ? explicit : nil }
        var seen = Set<String>()
        for d in candidateDirectories(home: home, nvmBins: nvmBins) + pathDirectories(path, cwd: cwd) where d.hasPrefix("/") && seen.insert(d).inserted {
            let c = (d as NSString).appendingPathComponent("codex")
            if isTrusted(c) { return c }
        }
        return nil
    }
    /// Root's or the user's own, and nobody else can replace it. Homebrew's folder is writable by admins, who could do anything anyway.
    public static func safeOwner(uid: UInt32, gid: UInt32, mode: UInt16, me: UInt32) -> Bool {
        guard uid == 0 || uid == me, mode & 0o002 == 0 else { return false }
        return mode & 0o020 == 0 || gid == 0 || gid == 80
    }
    public static func safeItem(_ p: String, me: UInt32 = getuid()) -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: p), let uid = (a[.ownerAccountID] as? NSNumber)?.uint32Value,
              let gid = (a[.groupOwnerAccountID] as? NSNumber)?.uint32Value, let mode = (a[.posixPermissions] as? NSNumber)?.uint16Value else { return false }
        return safeOwner(uid: uid, gid: gid, mode: mode, me: me)
    }
    public static func trustedExecutable(_ path: String, me: UInt32 = getuid()) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let real = (path as NSString).resolvingSymlinksInPath
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: real, isDirectory: &folder), !folder.boolValue, FileManager.default.isExecutableFile(atPath: real) else { return false }
        return Set([(path as NSString).deletingLastPathComponent, real, (real as NSString).deletingLastPathComponent]).allSatisfy { safeItem($0, me: me) }
    }
    /// No keys of any kind, and only trusted folders to run things from.
    public static func childEnvironment(_ env: [String: String], codex: String, home: String, nvmBins: [String] = [], isSafeFolder: (String) -> Bool = { safeItem($0) }) -> [String: String] {
        let keep: Set<String> = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "TERM", "CODEX_HOME", "SSL_CERT_FILE", "SSL_CERT_DIR", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY", "ALL_PROXY",
                                 "https_proxy", "http_proxy", "no_proxy", "all_proxy", "__CF_USER_TEXT_ENCODING"]
        var out = env.filter { keep.contains($0.key) || $0.key.hasPrefix("LC_") }, path: [String] = []
        let dirs = [(codex as NSString).deletingLastPathComponent, ((codex as NSString).resolvingSymlinksInPath as NSString).deletingLastPathComponent] + candidateDirectories(home: home, nvmBins: nvmBins) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        for d in dirs where d.hasPrefix("/") && !path.contains(d) && isSafeFolder(d) { path.append(d) }
        out["PATH"] = path.joined(separator: ":")
        return out
    }

    // MARK: locking it down

    /// Everything in Codex that could act, look or connect by itself. Names this Codex does not know are left out, since it refuses to start with them.
    static let disable = ["shell_tool", "unified_exec", "apps", "plugins", "browser_use", "browser_use_external", "computer_use", "in_app_browser", "image_generation", "view_image", "multi_agent", "multi_agent_v2",
                          "memories", "hooks", "goals", "sleep_tool", "tool_suggest", "web_search_request", "web_search_cached", "standalone_web_search", "skill_mcp_dependency_install", "request_permissions_tool", "skill_search", "remote_plugin"]
    public static func features(_ listing: String) -> Set<String> { Set(listing.split(separator: "\n").compactMap { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) }) }
    /// Nil when this Codex cannot switch its shell off: then it is not used at all.
    public static func disableFlags(_ features: Set<String>) -> [String]? {
        features.contains("shell_tool") ? disable.filter(features.contains).flatMap { ["--disable", $0] } : nil
    }
    /// Every server by name, or nil: one that cannot be named cannot be switched off.
    public static func serverNames(_ json: Data) -> [String]? {
        guard let all = try? JSONSerialization.jsonObject(with: json) as? [Any] else { return nil }
        var out: [String] = []
        for s in all { guard let n = (s as? [String: Any])?["name"] as? String, !n.isEmpty else { return nil }; out.append(n) }
        return out
    }
    public static func launch(flags: [String], servers: [String]) throws -> [String] {
        var out = ["app-server"] + flags + ["-c", "web_search=\"disabled\""]
        for n in servers {
            guard n.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { throw ActionError("The Codex server \"\(n)\" cannot be switched off. Rename or remove it in Codex first") }
            out += ["-c", "mcp_servers.\(n).enabled=false"]
        }
        return out
    }
    /// The running Codex must list only servers we switched off, with no tools. Returns the reason when it does not.
    public static func stillOn(_ page: [String: Any], off: Set<String>) -> String? {
        guard let data = page["data"] as? [[String: Any]] else { return "Could not confirm that Codex's own tools are off" }
        for s in data {
            let n = s["name"] as? String
            if n.map(off.contains) != true || (s["tools"] as? [String: Any])?.isEmpty == false { return "The Codex server \"\(n ?? "?")\" is still on, so Codex is not used. Switch it off in Codex first" }
        }
        return nil
    }
    /// What a turn may contain. Anything else means Codex did something by itself, and the turn is stopped.
    public static func allowed(item: String, tool: String?) -> Bool {
        item == "dynamicToolCall" ? tool == toolName : ["userMessage", "agentMessage", "reasoning", "plan", "contextCompaction"].contains(item)
    }

    // MARK: one request

    public static let toolName = "slipstream_actions"
    static let most = 24
    /// Our tools travel as one, so a whole group of actions comes in a single call and nothing waits for a second answer.
    static func tool(_ names: [String]) -> [String: Any] {
        ["type": "function", "name": toolName, "description": "Hand over the next actions, in order. Each is checked before it runs, and you see the result in the next message.",
         "inputSchema": ["type": "object", "required": ["actions"], "additionalProperties": false, "properties": ["actions": ["type": "array", "minItems": 1, "maxItems": most, "items":
            ["type": "object", "required": ["tool", "input"], "additionalProperties": false, "properties": ["tool": ["type": "string", "enum": names] as [String: Any], "input": ["type": "object", "additionalProperties": true, "description": "The fields of that tool"] as [String: Any]]] as [String: Any]] as [String: Any]]] as [String: Any]]
    }
    public struct Turn: @unchecked Sendable { public let instructions: String, items: [[String: Any]], tools: [[String: Any]] }

    /// An Anthropic request as one Codex turn. Pictures go inside the message, never to a file; only the newest two are sent.
    public static func turn(_ body: [String: Any]) -> Turn {
        let system = Providers.text(body["system"]), messages = body["messages"] as? [[String: Any]] ?? [], mine = body["tools"] as? [[String: Any]] ?? []
        var items: [[String: Any]] = []
        func say(_ s: String) {
            if items.last?["type"] as? String == "text", let t = items.last?["text"] as? String { items[items.count - 1]["text"] = t + "\n" + s } else { items.append(["type": "text", "text": s, "text_elements": [Any]()]) }
        }
        func show(_ b: [String: Any]) { if let u = (Providers.picture(b)?["image_url"] as? [String: Any])?["url"] as? String { items.append(["type": "image", "url": u]) } }
        for m in messages {
            let role = m["role"] as? String ?? "user"
            if messages.count > 1 { say("[\(role == "assistant" ? "you" : "user")]") }
            if let s = m["content"] as? String { say(s); continue }
            for b in m["content"] as? [[String: Any]] ?? [] {
                switch b["type"] as? String {
                case "text": say(b["text"] as? String ?? "")
                case "image": show(b)
                case "tool_use": say("did \(b["name"] as? String ?? "") \(Providers.json(b["input"] ?? [String: Any]()))")
                case "tool_result":
                    let words = Providers.text(b["content"])
                    say("result: " + (b["is_error"] as? Bool == true ? "Error: " : "") + (words.isEmpty ? "OK" : words))
                    for c in b["content"] as? [[String: Any]] ?? [] where c["type"] as? String == "image" { show(c) }
                default: break
                }
            }
        }
        var left = 2
        items = items.reversed().map { i in
            guard i["type"] as? String == "image" else { return i }
            left -= 1
            return left >= 0 ? i : ["type": "text", "text": "(an earlier picture of the screen)", "text_elements": [Any]()]
        }.reversed()
        guard !mine.isEmpty else { return Turn(instructions: "You answer inside an app called Slipstream. You have no tools. Reply with exactly the text described below and nothing else.\n\n" + system, items: items, tools: []) }
        let list = mine.compactMap { t -> String? in
            guard let n = t["name"] as? String else { return nil }
            let s = t["input_schema"] as? [String: Any]
            return "- \(n): \(t["description"] as? String ?? "") Input: \(Providers.json(s?["properties"] ?? [String: Any]())) Required: \((s?["required"] as? [String] ?? []).joined(separator: ", "))"
        }.joined(separator: "\n")
        return Turn(instructions: "You work inside an app called Slipstream. Your only tool is \(toolName). Call it once per turn with every action you want now, in order, each as {\"tool\": name, \"input\": fields}; then the turn is over and the results come in the next message. These are the tools you can name:\n\(list)\n\n" + system,
                    items: items, tools: [tool(mine.compactMap { $0["name"] as? String })])
    }
    /// The calls in what the model handed over, cleaned and capped.
    public static func calls(_ arguments: Any?) -> [(name: String, input: [String: Any])] {
        ((arguments as? [String: Any])?["actions"] as? [Any] ?? []).prefix(most).compactMap { a in
            guard let a = a as? [String: Any], let n = a["tool"] as? String, !n.isEmpty else { return nil }
            return (n, a["input"] as? [String: Any] ?? [:])
        }
    }
    /// The same pieces every other company's stream has, so one translator reads them all.
    public static func chunk(text: String) -> Data { data(["choices": [["index": 0, "delta": ["content": text]] as [String: Any]]]) }
    public static func chunk(calls: [(name: String, input: [String: Any])]) -> [Data] {
        calls.enumerated().map { i, c in data(["choices": [["index": 0, "delta": ["tool_calls": [["index": i, "id": "call_\(UUID().uuidString.prefix(8))_\(i)", "function": ["name": c.name, "arguments": Providers.json(c.input)]] as [String: Any]]]] as [String: Any]]]) }
    }
    public static func chunk(end: String) -> Data { data(["choices": [["index": 0, "delta": [String: Any](), "finish_reason": end] as [String: Any]]]) }
    public static func chunk(input: Int, output: Int) -> Data { data(["choices": [Any](), "usage": ["prompt_tokens": input, "completion_tokens": output]]) }
    private static func data(_ o: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8) }
}
