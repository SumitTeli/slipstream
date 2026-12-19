import Foundation
import Testing
@testable import SlipstreamCore

// The finding, trust and environment cases follow Freefall's ChatGPTPlanTests.swift and test_chatgpt_provider.py
// (MIT License, Copyright (c) 2026 Freefall contributors). See THIRD_PARTY.md.
@Suite struct ChatGPTPlanTests {
    @Test func needsNoKeyAndIsNeverTheDefault() {
        let p = Providers.all.first { $0.id == ChatGPTPlan.id }
        #expect(p?.isPlan == true && Providers.all[0].id != ChatGPTPlan.id && Providers.all.filter(\.isPlan).count == 1)
        #expect(ChatGPTPlan.explainer.contains("never reads your sign-in"))
    }
    @Test func findsCodexInUsualFoldersThenFullPathsOnly() {
        func find(_ path: String?, explicit: String? = nil, nvm: [String] = [], _ ok: @escaping (String) -> Bool) -> String? { ChatGPTPlan.find(path: path, home: "/h", explicit: explicit, nvmBins: nvm, cwd: "/w", isTrusted: ok) }
        #expect(find("/usr/bin:/bin") { $0 == "/h/.local/bin/codex" } == "/h/.local/bin/codex")
        #expect(find("/opt/x") { $0 == "/opt/x/codex" } == "/opt/x/codex")
        #expect(find(nil) { _ in false } == nil)
        #expect(find("", nvm: ["/h/.nvm/versions/node/v9.0.0/bin", "/h/.nvm/versions/node/v24.1.0/bin"]) { $0.hasPrefix("/h/.nvm") } == "/h/.nvm/versions/node/v24.1.0/bin/codex")
        #expect(find("/early") { ["/early/codex", "/h/.local/bin/codex"].contains($0) } == "/h/.local/bin/codex", "an earlier folder does not hide a usual install")
        #expect(find("/opt/x", explicit: "/custom/codex") { $0 == "/opt/x/codex" } == nil, "a chosen path is the only one tried")
        for e in ["codex", "./codex"] { #expect(find(nil, explicit: e) { _ in true } == nil) }
        for path in [".", "", ":", "./", "bin", "::bin:.", "/w", "/w/", "/w/."] {
            var asked: [String] = []
            #expect(find(path) { asked.append($0); return false } == nil)
            #expect(asked.allSatisfy { $0.hasPrefix("/") && !$0.hasPrefix("/w/") }, "\(path)")
        }
        #expect(ChatGPTPlan.pathDirectories(".:/usr/bin::bin:/w:/opt/x", cwd: "/w") == ["/usr/bin", "/opt/x"])
    }
    @Test func ownership() {
        func ok(_ uid: UInt32, _ gid: UInt32, _ mode: UInt16) -> Bool { ChatGPTPlan.safeOwner(uid: uid, gid: gid, mode: mode, me: 501) }
        #expect(ok(501, 20, 0o755) && ok(0, 0, 0o755) && ok(501, 80, 0o775))
        #expect(!ok(501, 20, 0o775) && !ok(501, 20, 0o757) && !ok(502, 20, 0o755))
    }
    @Test func trustOnDisk() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("codex-\(UUID().uuidString)"), exe = dir.appendingPathComponent("codex").path
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755]); defer { try? fm.removeItem(at: dir) }
        fm.createFile(atPath: exe, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        #expect(ChatGPTPlan.trustedExecutable(exe) && !ChatGPTPlan.trustedExecutable("codex") && !ChatGPTPlan.trustedExecutable(dir.path))
        try fm.setAttributes([.posixPermissions: 0o757], ofItemAtPath: exe); #expect(!ChatGPTPlan.trustedExecutable(exe))
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe); try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: dir.path); #expect(!ChatGPTPlan.trustedExecutable(exe))
    }
    @Test func codexGetsNoKeys() {
        let out = ChatGPTPlan.childEnvironment(["HOME": "/h", "PATH": ".:/evil", "OPENAI_API_KEY": "x", "ANTHROPIC_API_KEY": "x", "DYLD_INSERT_LIBRARIES": "x", "NODE_OPTIONS": "x", "LC_ALL": "C", "HTTPS_PROXY": "http://p"], codex: "/h/.local/bin/codex", home: "/h") { $0 != "/h/.bun/bin" }
        #expect(Set(out.keys) == ["HOME", "PATH", "LC_ALL", "HTTPS_PROXY"])
        let path = (out["PATH"] ?? "").split(separator: ":").map(String.init)
        #expect(path.first == "/h/.local/bin" && !path.contains("/evil") && !path.contains("/h/.bun/bin") && path.allSatisfy { $0.hasPrefix("/") })
    }
    @Test func lockdown() throws {
        #expect(ChatGPTPlan.disableFlags(["apps", "fast_mode"]) == nil, "no shell switch, no use")
        #expect(ChatGPTPlan.disableFlags(ChatGPTPlan.features("shell_tool   stable true\nfast_mode  stable true\napps beta false\n")) == ["--disable", "shell_tool", "--disable", "apps"])
        #expect(ChatGPTPlan.serverNames(Data(#"[{"name":"a"},{"name":"b"}]"#.utf8)) == ["a", "b"] && ChatGPTPlan.serverNames(Data("[]".utf8)) == [])
        for bad in ["Name Command", #"[{"x":1}]"#, #"[{"name":""}]"#, #"{"a":1}"#] { #expect(ChatGPTPlan.serverNames(Data(bad.utf8)) == nil, "\(bad)") }
        #expect(try ChatGPTPlan.launch(flags: [], servers: ["a-b"]).contains("mcp_servers.a-b.enabled=false"))
        for bad in ["a.b", "a b", "x=1", "a\nb", "a\n"] { #expect(throws: (any Error).self, "\(bad)") { try ChatGPTPlan.launch(flags: [], servers: [bad]) } }
        func page(_ n: String, _ t: [String: Any] = [:]) -> [String: Any] { ["data": [["name": n, "tools": t]]] }
        #expect(ChatGPTPlan.stillOn(page("a"), off: ["a"]) == nil)
        #expect(ChatGPTPlan.stillOn(page("a", ["send": 1]), off: ["a"]) != nil && ChatGPTPlan.stillOn(page("b"), off: ["a"]) != nil && ChatGPTPlan.stillOn([:], off: []) != nil)
    }
    @Test func onlyOurOwnToolMayRun() {
        for i in ["userMessage", "agentMessage", "reasoning"] { #expect(ChatGPTPlan.allowed(item: i, tool: nil)) }
        #expect(ChatGPTPlan.allowed(item: "dynamicToolCall", tool: ChatGPTPlan.toolName) && !ChatGPTPlan.allowed(item: "dynamicToolCall", tool: "other") && !ChatGPTPlan.allowed(item: "dynamicToolCall", tool: nil))
        for i in ["commandExecution", "fileChange", "mcpToolCall", "webSearch", "imageView", "somethingNew"] { #expect(!ChatGPTPlan.allowed(item: i, tool: nil), "\(i)") }
    }
    @Test func aRequestBecomesOneTurn() {
        func pic(_ s: String) -> [String: Any] { ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": s]] }
        let t = ChatGPTPlan.turn(["system": "Be brief.", "tools": [["name": "click", "description": "Click.", "input_schema": ["type": "object", "properties": ["x": ["type": "number"]], "required": ["x"]]]], "messages": [
            ["role": "user", "content": [["type": "text", "text": "Go"], pic("one")]],
            ["role": "assistant", "content": [["type": "tool_use", "id": "1", "name": "click", "input": ["x": 3]]]],
            ["role": "user", "content": [["type": "tool_result", "tool_use_id": "1", "is_error": true, "content": [["type": "text", "text": "missed"], pic("two")]], pic("three")]]]])
        let words = t.items.compactMap { $0["text"] as? String }.joined(separator: "\n"), urls = t.items.compactMap { $0["url"] as? String }
        #expect(urls == ["data:image/jpeg;base64,two", "data:image/jpeg;base64,three"], "the newest two only")
        #expect(words.contains("Go") && words.contains(#"did click {"x":3}"#) && words.contains("Error: missed") && words.contains("an earlier picture"))
        #expect(t.tools.count == 1 && t.instructions.contains("Be brief.") && t.instructions.contains("- click: Click."))
        #expect(ChatGPTPlan.turn(["system": "S", "messages": [["role": "user", "content": "hi"]]]).tools.isEmpty)
    }
    @Test func whatItHandsOverIsCleaned() {
        let got = ChatGPTPlan.calls(["actions": [["tool": "click", "input": ["x": 1]], ["tool": ""], "junk", ["input": [:]], ["tool": "finish"]]])
        #expect(got.map(\.name) == ["click", "finish"])
        #expect(ChatGPTPlan.calls(nil).isEmpty && ChatGPTPlan.calls(["actions": "x"]).isEmpty)
        #expect(ChatGPTPlan.calls(["actions": Array(repeating: ["tool": "click"], count: 500)]).count == ChatGPTPlan.most)
    }
}
