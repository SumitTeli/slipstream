import Foundation
import os
import SlipstreamCore

// The conversation with Codex's app server, and the order of its checks, follow Freefall (src/freefall/providers/chatgpt.py), MIT License. See THIRD_PARTY.md.

/// The user's own Codex, running without a shell, files, web or servers of its own. One process answers every request; it starts with the first.
actor Codex {
    static let shared = Codex()
    private struct Message: @unchecked Sendable {
        let o: [String: Any]
        var method: String? { o["method"] as? String }
        var params: [String: Any] { o["params"] as? [String: Any] ?? [:] }
    }
    private var process: Process?
    private var input: FileHandle?
    private var opening: Task<Void, Error>?
    private var next = 0
    private var waiting: [Int: CheckedContinuation<Message, Error>] = [:]
    private var threads: [String: AsyncStream<Message>.Continuation] = [:]
    /// The last lines Codex complained with, to explain why it stopped.
    private let complaint = OSAllocatedUnfairLock(initialState: "")

    // MARK: starting

    private static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }
    private static var nvm: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: home + "/.nvm/versions/node")) ?? []).map { "\(home)/.nvm/versions/node/\($0)/bin" }
    }
    static func find() -> String? {
        let env = ProcessInfo.processInfo.environment
        return ChatGPTPlan.find(path: env["PATH"], home: home, explicit: env["SLIPSTREAM_CODEX_BIN"], nvmBins: nvm, isTrusted: { ChatGPTPlan.trustedExecutable($0) })
    }
    private static func environment(_ codex: String) -> [String: String] {
        var e = ChatGPTPlan.childEnvironment(ProcessInfo.processInfo.environment, codex: codex, home: home, nvmBins: nvm)
        // Only the tests' stand-in for Codex reads these.
        if ProcessInfo.processInfo.environment["SLIPSTREAM_TEST_PORT"] != nil { for (k, v) in ProcessInfo.processInfo.environment where k.hasPrefix("CODEX_STUB_") { e[k] = v } }
        return e
    }
    /// An empty folder, so no project's settings or files come along.
    private static func desk() throws -> URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Slipstream/chatgpt")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return u
    }
    /// A short Codex command. Nil when it fails or takes too long.
    private static func ask(_ codex: String, _ args: [String]) async -> Data? {
        await Task.detached { () -> Data? in
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: codex); p.arguments = args; p.environment = environment(codex)
            p.currentDirectoryURL = URL(fileURLWithPath: home)
            p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return nil }
            let late = DispatchWorkItem { p.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: late)
            let d = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit(); late.cancel()
            return p.terminationStatus == 0 ? d : nil
        }.value
    }
    /// Ready to answer, or the reason why not, in plain words.
    func ready() async throws {
        if let t = opening { return try await t.value }
        let t = Task { try await self.open() }
        opening = t
        do { try await t.value } catch { if opening == t { close() }; throw error }
    }
    private func open() async throws {
        let began = now()
        guard let codex = Self.find() else { throw APIError(description: ChatGPTPlan.installHint) }
        guard let listed = await Self.ask(codex, ["features", "list"]), let flags = ChatGPTPlan.disableFlags(ChatGPTPlan.features(String(decoding: listed, as: UTF8.self))) else {
            throw APIError(description: "This Codex cannot be locked down, so it is not used. Update Codex and try again")
        }
        // Asked with the same switches: with plugins off, their servers are gone, and switching off a missing one stops Codex from starting.
        guard let s = await Self.ask(codex, flags + ["mcp", "list", "--json"]), let servers = ChatGPTPlan.serverNames(s) else { throw APIError(description: "Could not read which servers Codex uses, so it is not used") }
        let args: [String]
        do { args = try ChatGPTPlan.launch(flags: flags, servers: servers) } catch { throw APIError(description: "\(error)") }
        let p = Process(), i = Pipe(), o = Pipe(), e = Pipe()
        p.executableURL = URL(fileURLWithPath: codex); p.arguments = args; p.environment = Self.environment(codex); p.currentDirectoryURL = try Self.desk()
        p.standardInput = i; p.standardOutput = o; p.standardError = e
        // Writing to a Codex that has just stopped must be an error, not the end of this app.
        _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let (lines, feed) = AsyncStream<Data>.makeStream()
        do { try p.run() } catch { throw APIError(description: "Could not start Codex: \(error.localizedDescription)") }
        process = p; input = i.fileHandleForWriting
        complaint.withLock { $0 = "" }
        Thread.detachNewThread {
            var held = Data()
            while case let d = o.fileHandleForReading.availableData, !d.isEmpty {
                held.append(d)
                while let n = held.firstIndex(of: 10) { feed.yield(held[held.startIndex..<n]); held = Data(held[held.index(after: n)...]) }
            }
            feed.finish()
        }
        e.fileHandleForReading.readabilityHandler = { [complaint] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { complaint.withLock { $0 = String(($0 + String(decoding: d, as: UTF8.self)).suffix(300)) } }
        }
        Task {
            for await l in lines { if let o = (try? JSONSerialization.jsonObject(with: l)) as? [String: Any] { self.arrived(Message(o: o)) } }
            self.ended(p)
        }
        _ = try await request("initialize", ["clientInfo": ["name": "slipstream", "title": "Slipstream", "version": "0.1"], "capabilities": ["experimentalApi": true]], 30)
        try write(["method": "initialized"])
        let account = try await request("account/read", [:], 30)["account"] as? [String: Any]
        guard account?["type"] as? String == "chatgpt" else { throw APIError(description: ChatGPTPlan.signInHint) }
        var cursor: String?
        for n in 0... {
            let page = try await request("mcpServerStatus/list", ["detail": "toolsAndAuthOnly"].merging(cursor.map { ["cursor": $0] } ?? [:]) { $1 }, 30)
            if let why = ChatGPTPlan.stillOn(page, off: Set(servers)) { throw APIError(description: why) }
            cursor = page["nextCursor"] as? String
            if cursor == nil { break }
            guard n < 50 else { throw APIError(description: "Could not confirm that Codex's own tools are off") }
        }
        Metrics.log("codex_start", since: began)
    }
    func close() {
        opening = nil
        try? input?.close(); input = nil
        process?.terminate(); process = nil
        fail("Codex stopped")
    }
    private func ended(_ p: Process) {
        guard process === p else { return }
        process = nil; input = nil; opening = nil
        let why = complaint.withLock { $0 }.split(separator: "\n").last.map { ": " + Secrets.scrub(String($0.prefix(160))) } ?? ""
        fail("Codex stopped" + why)
    }
    private func fail(_ why: String) {
        let w = waiting, t = threads
        waiting = [:]; threads = [:]
        w.values.forEach { $0.resume(throwing: APIError(description: why, retryable: true)) }
        t.values.forEach { $0.finish() }
    }

    // MARK: messages

    private func write(_ o: [String: Any]) throws {
        guard let input else { throw APIError(description: "Codex is not running", retryable: true) }
        do { try input.write(contentsOf: try JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes) + Data([10])) } catch { throw APIError(description: "Codex is not running", retryable: true) }
    }
    private func arrived(_ m: Message) {
        if m.method != nil {
            if let t = m.params["threadId"] as? String, let c = threads[t] { c.yield(m) }
            // A question about no request of ours gets a no.
            else if let id = m.o["id"] { try? write(["id": id, "error": ["code": -32601, "message": "not supported"]]) }
        } else if let id = m.o["id"] as? Int { waiting.removeValue(forKey: id)?.resume(returning: m) }
    }
    private func give(up id: Int, _ method: String) { waiting.removeValue(forKey: id)?.resume(throwing: APIError(description: "Codex did not answer in time", retryable: true)) }
    private func request(_ method: String, _ params: [String: Any], _ limit: Double = 30) async throws -> [String: Any] {
        next += 1
        let id = next
        let late = Task { try await Task.sleep(for: .seconds(limit)); self.give(up: id, method) }
        defer { late.cancel() }
        let m: Message = try await withCheckedThrowingContinuation { c in
            waiting[id] = c
            do { try write(["method": method, "id": id, "params": params]) } catch { waiting.removeValue(forKey: id)?.resume(throwing: error) }
        }
        if let e = m.o["error"] as? [String: Any] { throw APIError(description: "Codex: " + Secrets.scrub(String((e["message"] as? String ?? "error").prefix(200)))) }
        return m.o["result"] as? [String: Any] ?? [:]
    }

    /// The models this plan offers.
    func models() async throws -> [String] {
        try await ready()
        return (try await request("model/list", [:])["data"] as? [[String: Any]] ?? []).filter { $0["hidden"] as? Bool != true }.compactMap { $0["model"] as? String ?? $0["id"] as? String }
    }

    // MARK: one answer

    private func forget(_ thread: String) { threads.removeValue(forKey: thread)?.finish() }
    private func interrupt(_ thread: String, _ turn: String) async { _ = try? await request("turn/interrupt", ["threadId": thread, "turnId": turn], 5) }
    private func say(no id: Any, to method: String) {
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval": try? write(["id": id, "result": ["decision": "cancel"]])
        case "execCommandApproval", "applyPatchApproval": try? write(["id": id, "result": ["decision": "abort"]])
        default: try? write(["id": id, "error": ["code": -32601, "message": "not supported"]])
        }
    }

    /// The answer as the same events Claude sends, so nothing after this knows the difference.
    nonisolated func stream(_ body: [String: Any], timeout: Double) -> AsyncThrowingStream<Data, Error> {
        let t = ChatGPTPlan.turn(body), model = body["model"] as? String ?? "default", effort = (body["output_config"] as? [String: Any])?["effort"] as? String ?? "low"
        return AsyncThrowingStream { c in
            let job = Task {
                do { try await self.answer(t, model: model, effort: effort, timeout: timeout) { c.yield($0) }; c.finish() } catch { c.finish(throwing: error) }
            }
            c.onTermination = { _ in job.cancel() }
        }
    }
    private func answer(_ t: ChatGPTPlan.Turn, model: String, effort: String, timeout: Double, _ out: @escaping @Sendable (Data) -> Void) async throws {
        try await ready()
        var start: [String: Any] = ["baseInstructions": t.instructions, "sandbox": "read-only", "approvalPolicy": "never", "ephemeral": true, "dynamicTools": t.tools, "config": ["web_search": "disabled"], "serviceName": "slipstream", "cwd": try Self.desk().path]
        if model != "default" { start["model"] = model }
        guard let thread = (try await request("thread/start", start)["thread"] as? [String: Any])?["id"] as? String else { throw APIError(description: "Codex gave no answer", retryable: true) }
        let (events, feed) = AsyncStream<Message>.makeStream()
        threads[thread] = feed
        var turn = "", finished = false
        defer {
            forget(thread)
            // Stopped early, by the user or because the actions are all here: let Codex rest too.
            if !turn.isEmpty, !finished { let id = turn; Task { await self.interrupt(thread, id) } }
        }
        turn = (try await request("turn/start", ["threadId": thread, "input": t.items, "effort": effort])["turn"] as? [String: Any])?["id"] as? String ?? ""
        let late = Task { try await Task.sleep(for: .seconds(timeout)); self.forget(thread) }
        defer { late.cancel() }
        let tr = Translator(model: model)
        func pass(_ d: Data) { tr.feed(d).forEach(out) }
        func close(_ why: String) { pass(ChatGPTPlan.chunk(end: why)); tr.finish().forEach(out) }
        var message: String?
        for await m in events {
            let p = m.params, item = p["item"] as? [String: Any]
            if let id = m.o["id"], let method = m.method {
                guard method == "item/tool/call", p["tool"] as? String == ChatGPTPlan.toolName, p["namespace"] is NSNull || p["namespace"] == nil, !t.tools.isEmpty else {
                    say(no: id, to: method)
                    throw APIError(description: "Codex tried to do something by itself, so it was stopped")
                }
                let calls = ChatGPTPlan.calls(p["arguments"])
                guard !calls.isEmpty else { try write(["id": id, "result": ["success": false, "contentItems": [["type": "inputText", "text": "actions must hold at least one {tool, input}"]]]]); continue }
                try write(["id": id, "result": ["success": true, "contentItems": [["type": "inputText", "text": "Received. End your turn now; the results come in the next message."]]]])
                ChatGPTPlan.chunk(calls: calls).forEach(pass)
                return close("tool_calls")
            }
            switch m.method {
            case "item/started":
                guard ChatGPTPlan.allowed(item: item?["type"] as? String ?? "", tool: item?["tool"] as? String) else { throw APIError(description: "Codex tried to do something by itself, so it was stopped") }
            case "item/agentMessage/delta":
                let id = p["itemId"] as? String
                if let message, message != id { pass(ChatGPTPlan.chunk(text: "\n")) }
                message = id
                pass(ChatGPTPlan.chunk(text: p["delta"] as? String ?? ""))
            case "thread/tokenUsage/updated":
                if let l = (p["tokenUsage"] as? [String: Any])?["last"] as? [String: Any] { pass(ChatGPTPlan.chunk(input: l["inputTokens"] as? Int ?? 0, output: l["outputTokens"] as? Int ?? 0)) }
            case "error" where p["willRetry"] as? Bool != true:
                throw APIError(description: "ChatGPT: " + Secrets.scrub(String(((p["error"] as? [String: Any])?["message"] as? String ?? "unknown error").prefix(200))))
            case "turn/completed":
                finished = true
                let r = p["turn"] as? [String: Any]
                if r?["status"] as? String == "failed" { throw APIError(description: "ChatGPT: " + Secrets.scrub(String(((r?["error"] as? [String: Any])?["message"] as? String ?? "unknown error").prefix(200)))) }
                return close("stop")
            default: break
            }
        }
        try Task.checkCancellation()
        throw APIError(description: process == nil ? "Codex stopped in the middle" : "ChatGPT took too long to answer. Try again", retryable: true)
    }
}
