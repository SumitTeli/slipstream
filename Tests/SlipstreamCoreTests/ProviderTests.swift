import Foundation
import Testing
@testable import SlipstreamCore

// The stream cases are adapted from Freefall's (MIT) test_provider_sse.py, test_providers.py and test_gemini_providers.py,
// with the tool-call and picture cases added because Freefall's adapters only stream text.
@Suite struct ProviderTests {
    static func obj(_ s: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }
    /// Runs raw event-stream lines through the splitter, the translator and the assembler, as the app does.
    func run(_ lines: [String], model: String = "m") -> (m: MessageAssembler, events: [StreamEvent], raw: [[String: Any]]) {
        var sse = SSEData(), out: [Data] = []
        let t = Translator(model: model)
        for l in lines { for j in sse.feed(l) { out += t.feed(Data(j.utf8)) } }
        for j in sse.flush() { out += t.feed(Data(j.utf8)) }
        out += t.finish()
        let m = MessageAssembler()
        let raw = out.map { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] ?? [:] }
        return (m, out.flatMap { m.feed($0) }, raw)
    }
    func chunk(_ delta: String, finish: String = "null") -> String { "data: {\"choices\":[{\"index\":0,\"delta\":\(delta),\"finish_reason\":\(finish)}]}" }
    func tools(_ r: (m: MessageAssembler, events: [StreamEvent], raw: [[String: Any]])) -> [ToolCall] { r.events.compactMap { if case .tool(let c) = $0 { return c } else { return nil } } }

    // MARK: SSE (Freefall test_provider_sse.py)
    @Test func multilineEventKeepsNestedDataAndIgnoresComments() {
        var s = SSEData(), got: [String] = []
        for l in ["event: message", "data: {\"choices\": [", ": keepalive", "data: {\"delta\": {\"content\": \"hello\"}}", "data:]}", "", "data: [DONE]", "", "data: {\"x\":1}"] { got += s.feed(l) }
        #expect(got.count == 3 && got[1] == "[DONE]" && got[2] == "{\"x\":1}") // Freefall stops at [DONE]; the translator ignores what follows
        #expect((Self.obj(got[0])["choices"] as? [[String: Any]])?.first?["delta"] != nil)
    }
    @Test func blankLineDiscardsIncompleteEventAndEndKeepsLast() {
        var s = SSEData(), got: [String] = []
        for l in ["data: {\"choices\":", "", "data: {\"choices\":", "data: [{\"delta\": {\"content\": \"last\"}}]}"] { got += s.feed(l) }
        got += s.flush()
        #expect(got.count == 1)
        #expect(got[0].contains("last"))
    }
    @Test func singleLineEventsWithoutSeparators() {
        var s = SSEData(), got: [String] = []
        for l in ["data: {\"a\":1}", "data: {\"a\":2}", "data: [DONE]"] { got += s.feed(l) }
        #expect(got == ["{\"a\":1}", "{\"a\":2}", "[DONE]"])
    }
    @Test func badLineDoesNotHideNextCompleteObject() {
        var s = SSEData()
        #expect(s.feed("data: not-json").isEmpty)
        #expect(s.feed("data: {\"ok\":true}") == ["{\"ok\":true}"])
    }
    // MARK: text, endings
    @Test func textReply() {
        let r = run([chunk("{\"role\":\"assistant\",\"content\":\"\"}"), chunk("{\"content\":\"Hel\"}"), chunk("{\"content\":\"lo\"}"), chunk("{}", finish: "\"stop\""),
                     "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":10,\"completion_tokens\":3,\"prompt_tokens_details\":{\"cached_tokens\":4}}}", "data: [DONE]"])
        #expect(r.m.content.first?["text"] as? String == "Hello")
        #expect(r.m.stopReason == "end_turn" && r.m.finished)
        #expect(r.m.usage["input_tokens"] as? Int == 6 && r.m.usage["output_tokens"] as? Int == 3 && r.m.usage["cache_read_input_tokens"] as? Int == 4)
    }
    @Test func nullContentAndReasoningAreIgnored() {
        let r = run([chunk("{\"content\":null,\"reasoning_content\":\"hmm\"}"), chunk("{\"reasoning\":\"more\",\"content\":\"Hi\"}"), chunk("{\"content\":null}", finish: "\"stop\"")])
        #expect(r.m.content.count == 1 && r.m.content.first?["text"] as? String == "Hi")
        #expect(!r.events.contains { if case .note = $0 { return true } else { return false } })
    }
    @Test func missingDoneStillFinishesWhenAReasonWasGiven() {
        let r = run([chunk("{\"content\":\"ok\"}", finish: "\"stop\"")])
        #expect(r.m.finished && r.m.stopReason == "end_turn")
    }
    @Test func cutOffStreamIsAnErrorNotASuccess() {
        let r = run([chunk("{\"content\":\"half\"}")])
        #expect(!r.m.finished)
        #expect(r.events.contains { if case .failed(let s) = $0 { return s.contains("cut off") } else { return false } })
    }
    @Test func emptyStreamIsAnError() {
        let r = run([])
        #expect(r.events.contains { if case .failed = $0 { return true } else { return false } })
    }
    @Test func doneWithoutReasonIsEndTurn() {
        let r = run([chunk("{\"content\":\"ok\"}"), "data: [DONE]"])
        #expect(r.m.finished && r.m.stopReason == "end_turn")
    }
    @Test func lengthBecomesMaxTokens() {
        #expect(run([chunk("{\"content\":\"x\"}", finish: "\"length\""), "data: [DONE]"]).m.stopReason == "max_tokens")
    }
    @Test func errorObjectInsideStreamFails() {
        let r = run([chunk("{\"content\":\"a\"}"), "data: {\"error\":{\"message\":\"overloaded\",\"code\":529}}"])
        #expect(r.events.contains { if case .failed(let s) = $0 { return s == "overloaded" } else { return false } })
        #expect(!r.m.finished)
    }
    @Test func errorAsPlainStringOrList() {
        #expect(run(["data: {\"error\":\"nope\"}"]).events.contains { if case .failed(let s) = $0 { return s == "nope" } else { return false } })
        #expect(run(["data: [{\"error\":{\"status\":\"X\",\"message\":\"listed\"}}]"]).events.contains { if case .failed(let s) = $0 { return s == "listed" } else { return false } })
    }
    @Test func serverThatIgnoredStreamSendsAWholeMessage() {
        let r = run(["data: {\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"whole\"},\"finish_reason\":\"stop\"}]}"])
        #expect(r.m.content.first?["text"] as? String == "whole")
    }

    // MARK: tool calls
    @Test func toolCallArgumentsInPieces() {
        let r = run([chunk("{\"role\":\"assistant\",\"tool_calls\":[{\"index\":0,\"id\":\"call_1\",\"type\":\"function\",\"function\":{\"name\":\"click\",\"arguments\":\"\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"{\\\"x\\\": 1\"}}]}"), chunk("{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\", \\\"y\\\": 2}\"}}]}"),
                     chunk("{}", finish: "\"tool_calls\""), "data: [DONE]"])
        let t = tools(r)
        #expect(t.count == 1 && t[0].id == "call_1" && t[0].name == "click")
        #expect(t[0].input?["x"] as? Int == 1 && t[0].input?["y"] as? Int == 2)
        #expect(r.m.stopReason == "tool_use")
    }
    @Test func parallelCallsByIndexInterleaved() {
        let r = run([chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"name\":\"zoom\",\"arguments\":\"{\\\"x1\\\":\"}},{\"index\":1,\"id\":\"b\",\"function\":{\"name\":\"open_app\",\"arguments\":\"{\\\"name\\\":\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":1,\"function\":{\"arguments\":\"\\\"Notes\\\"}\"}},{\"index\":0,\"function\":{\"arguments\":\"5}\"}}]}"),
                     chunk("{}", finish: "\"tool_calls\"")])
        let t = tools(r)
        #expect(t.map(\.name) == ["zoom", "open_app"])
        #expect(t[0].input?["x1"] as? Int == 5 && t[1].input?["name"] as? String == "Notes")
    }
    @Test func callArrivingWholeAndSecondCallWholeAtTheSameIndex() {
        let r = run([chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"name\":\"finish\",\"arguments\":\"{\\\"reply\\\":\\\"Done\\\"}\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"b\",\"function\":{\"name\":\"zoom\",\"arguments\":\"{\\\"x1\\\":1}\"}}]}"), chunk("{}", finish: "\"stop\"")])
        #expect(tools(r).map(\.id) == ["a", "b"])
        #expect(r.m.stopReason == "tool_use") // "stop" together with tool calls still means tools
    }
    @Test func wholeCallsWithoutIdsOrIndexGetMadeUpUniqueIds() {
        let r = run([chunk("{\"tool_calls\":[{\"function\":{\"name\":\"a\",\"arguments\":\"{}\"}},{\"function\":{\"name\":\"b\",\"arguments\":\"{\\\"k\\\":1}\"}}]}"), chunk("{}", finish: "\"tool_calls\"")])
        let t = tools(r)
        #expect(t.map(\.name) == ["a", "b"] && !t[0].id.isEmpty && t[0].id != t[1].id && t[1].input?["k"] as? Int == 1)
    }
    @Test func sameIndexWithoutIdsAndNewNameIsAnotherCall() {
        let r = run([chunk("{\"tool_calls\":[{\"index\":0,\"function\":{\"name\":\"a\",\"arguments\":\"{\\\"k\\\":1}\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":0,\"function\":{\"name\":\"b\",\"arguments\":\"{\\\"k\\\":2}\"}}]}"), chunk("{}", finish: "\"tool_calls\"")])
        #expect(tools(r).map(\.name) == ["a", "b"])
    }
    @Test func nameRepeatedOnEveryDeltaIsNotAppended() {
        let r = run([chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"name\":\"click\",\"arguments\":\"{\\\"x\\\":\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":0,\"function\":{\"name\":\"click\",\"arguments\":\"3}\"}}]}"), chunk("{}", finish: "\"tool_calls\"")])
        #expect(tools(r).count == 1 && tools(r)[0].name == "click" && tools(r)[0].input?["x"] as? Int == 3)
    }
    @Test func argumentsBeforeTheNameWait() {
        let r = run([chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"arguments\":\"{\\\"x\\\":1\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":0,\"function\":{\"name\":\"click\",\"arguments\":\"}\"}}]}"), chunk("{}", finish: "\"tool_calls\"")])
        #expect(tools(r).first?.name == "click" && tools(r).first?.input?["x"] as? Int == 1)
    }
    @Test func argumentsAsAnObjectAndNoArgumentsAtAll() {
        let r = run([chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"name\":\"click\",\"arguments\":{\"x\":4}}},{\"index\":1,\"id\":\"b\",\"function\":{\"name\":\"watch\"}}]}"), chunk("{}", finish: "\"tool_calls\"")])
        let t = tools(r)
        #expect(t[0].input?["x"] as? Int == 4 && t[1].name == "watch" && t[1].input?.isEmpty == true)
    }
    @Test func textThenToolCallIsOrdered() {
        let r = run([chunk("{\"content\":\"Opening\"}"), chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"name\":\"open_app\",\"arguments\":\"{\\\"name\\\":\\\"Notes\\\"}\"}}]}"), chunk("{}", finish: "\"tool_calls\""), "data: [DONE]"])
        #expect(r.m.content.map { $0["type"] as? String } == ["text", "tool_use"])
    }
    @Test func firstToolRunsBeforeTheReplyEnds() {
        // The first call is whole when the second starts, so it is reported then, not at the end.
        var sse = SSEData(), t = Translator(), m = MessageAssembler(), seen: [String] = []
        let lines = [chunk("{\"tool_calls\":[{\"index\":0,\"id\":\"a\",\"function\":{\"name\":\"zoom\",\"arguments\":\"{}\"}}]}"),
                     chunk("{\"tool_calls\":[{\"index\":1,\"id\":\"b\",\"function\":{\"name\":\"watch\",\"arguments\":\"\"}}]}")]
        for l in lines { for j in sse.feed(l) { for e in t.feed(Data(j.utf8)) { for ev in m.feed(e) { if case .tool(let c) = ev { seen.append(c.name) } } } } }
        #expect(seen == ["zoom"])
        _ = t.finish()
    }

    // MARK: requests
    func body(_ messages: [[String: Any]], model: String = "m") -> [String: Any] {
        ["model": model, "max_tokens": 16000, "stream": true, "cache_control": ["type": "ephemeral"],
         "system": [["type": "text", "text": "Be brief.", "cache_control": ["type": "ephemeral"]], ["type": "text", "text": "Prefs."]],
         "tools": [["name": "click", "description": "Click.", "input_schema": ["type": "object", "properties": ["x": ["type": "number"]], "required": ["x"], "additionalProperties": false]]],
         "messages": messages, "output_config": ["effort": "low"]]
    }
    static let openai = Providers.named("openai")
    func msgs(_ o: [String: Any]) -> [[String: Any]] { o["messages"] as? [[String: Any]] ?? [] }

    @Test func systemToolsAndCacheControl() {
        let o = Providers.translate(body([["role": "user", "content": "hi"]]), for: Self.openai)
        let m = msgs(o)
        #expect(m[0]["role"] as? String == "system" && m[0]["content"] as? String == "Be brief.\n\nPrefs.")
        #expect(m[1]["content"] as? String == "hi")
        let fn = ((o["tools"] as? [[String: Any]])?.first?["function"]) as? [String: Any]
        #expect(fn?["name"] as? String == "click" && (fn?["parameters"] as? [String: Any])?["required"] != nil)
        #expect(!String(decoding: (try? JSONSerialization.data(withJSONObject: o)) ?? Data(), as: UTF8.self).contains("cache_control"))
        #expect(o["stream_options"] != nil && o["stream"] as? Bool == true)
    }
    @Test func limitNameAndSize() {
        #expect(Providers.translate(body([]), for: Self.openai)["max_completion_tokens"] as? Int == 16000 + 2048)
        let g = Providers.translate(body([]), for: Providers.named("groq"))
        #expect(g["max_tokens"] as? Int == 8192 && g["max_completion_tokens"] == nil)
    }
    @Test func geminiGetsPlainSchemas() {
        func params(_ p: String) -> [String: Any] { (((Providers.translate(body([]), for: Providers.named(p))["tools"] as? [[String: Any]])?.first?["function"]) as? [String: Any])?["parameters"] as? [String: Any] ?? [:] }
        #expect(params("gemini")["additionalProperties"] == nil && params("openai")["additionalProperties"] != nil)
    }
    @Test func toolUseAndResultsStayTogether() {
        let o = Providers.translate(body([
            ["role": "user", "content": "go"],
            ["role": "assistant", "content": [["type": "thinking", "thinking": "hmm", "signature": "s"], ["type": "tool_use", "id": "t1", "name": "click", "input": ["x": 1], "toolset_name": "computer"], ["type": "tool_use", "id": "t2", "name": "click", "input": ["x": 2]]]],
            ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t1", "content": [["type": "text", "text": "OK"]]],
                                         ["type": "tool_result", "tool_use_id": "t2", "is_error": true, "content": "outside the screen"],
                                         ["type": "text", "text": "Not finished yet"]]]]), for: Self.openai)
        let m = msgs(o)
        #expect(m.map { $0["role"] as? String } == ["system", "user", "assistant", "tool", "tool", "user"])
        let calls = m[2]["tool_calls"] as? [[String: Any]] ?? []
        #expect(calls.count == 2 && calls[0]["id"] as? String == "t1" && m[2]["content"] == nil)
        #expect(((calls[0]["function"] as? [String: Any])?["arguments"] as? String) == "{\"x\":1}")
        #expect(m[3]["tool_call_id"] as? String == "t1" && m[3]["content"] as? String == "OK")
        #expect(m[4]["content"] as? String == "Error: outside the screen")
        #expect(m[5]["content"] as? String == "Not finished yet")
    }
    @Test func pictureInAToolResultBecomesAUserMessageAfterTheToolMessages() {
        let o = Providers.translate(body([
            ["role": "assistant", "content": [["type": "tool_use", "id": "t1", "name": "zoom", "input": [String: Any]()], ["type": "tool_use", "id": "t2", "name": "zoom", "input": [String: Any]()]]],
            ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t1", "content": [["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": "QUJD"]]]],
                                         ["type": "tool_result", "tool_use_id": "t2", "content": [["type": "text", "text": "fine"]]],
                                         ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": "REVG"]]]]]), for: Self.openai)
        let m = msgs(o)
        #expect(m.map { $0["role"] as? String } == ["system", "assistant", "tool", "tool", "user"])
        #expect(m[2]["tool_call_id"] as? String == "t1" && m[3]["content"] as? String == "fine")
        let parts = m[4]["content"] as? [[String: Any]] ?? []
        let urls = parts.compactMap { ($0["image_url"] as? [String: Any])?["url"] as? String }
        #expect(urls == ["data:image/jpeg;base64,QUJD", "data:image/png;base64,REVG"])
    }
    @Test func assistantWithOnlyThinkingIsDroppedAndTextKept() {
        let m = msgs(Providers.translate(body([["role": "assistant", "content": [["type": "thinking", "thinking": "x"]]], ["role": "assistant", "content": [["type": "text", "text": "Done"]]]]), for: Self.openai))
        #expect(m.count == 2 && m[1]["content"] as? String == "Done")
    }
    @Test func effortPerVendor() {
        var b = body([]); b["thinking"] = ["type": "disabled"]
        #expect(Providers.translate(b, for: Self.openai)["reasoning_effort"] as? String == "low")
        #expect(Providers.translate(b, for: Providers.named("ollama"))["reasoning_effort"] as? String == "none")
        #expect(Providers.translate(b, for: Providers.named("ollama"))["think"] as? Bool == false)
        #expect((Providers.translate(b, for: Providers.named("deepseek"))["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        #expect(Providers.translate(b, for: Providers.named("groq"))["reasoning_effort"] == nil)
        var h = body([]); h["output_config"] = ["effort": "high"]
        #expect(Providers.translate(h, for: Self.openai)["reasoning_effort"] as? String == "high")
        #expect(Providers.translate(h, for: Providers.named("deepseek"))["thinking"] == nil)
        #expect(Providers.translate(b, for: Self.openai, reasoning: false)["reasoning_effort"] == nil)
    }
    @Test func toolChoiceMaps() {
        var b = body([]); b["tool_choice"] = ["type": "any"]
        #expect(Providers.translate(b, for: Self.openai)["tool_choice"] as? String == "required")
    }

    // MARK: providers, addresses, lists
    @Test func theListIsCompleteAndSafe() {
        #expect(Providers.all.map(\.id) == ["claude", "openai", "chatgpt", "gemini", "groq", "openrouter", "deepseek", "ollama", "lmstudio", "custom"])
        #expect(Providers.named("nonsense").id == "claude" && Providers.named(nil).id == "claude")
        #expect(Providers.named("ollama").base == "http://localhost:11434/v1" && !Providers.named("ollama").needsKey)
        #expect(Providers.named("lmstudio").base == "http://localhost:1234/v1" && !Providers.named("lmstudio").needsKey)
        for p in Providers.all where p.id != "custom" && !p.isPlan { #expect(Providers.problem(with: p.base) == nil, "\(p.id)") }
        #expect(Set(Providers.all.map(\.keyEnv)).count == Providers.all.count) // one provider's key can never ride to another
    }
    @Test func addressRules() {
        #expect(Providers.normalize(" https://x.example/v1/chat/completions/ ") == "https://x.example/v1")
        #expect(Providers.normalize("http://localhost:11434/v1/") == "http://localhost:11434/v1")
        #expect(Providers.problem(with: "https://u:p@x.example/v1") != nil)
        #expect(Providers.problem(with: "https://x.example@evil.example/v1") != nil)
        #expect(Providers.problem(with: "http://example.com/v1") != nil) // cleartext to another computer
        #expect(Providers.problem(with: "http://127.0.0.1:8000/v1") == nil)
        #expect(Providers.problem(with: "ftp://x.example") != nil && Providers.problem(with: "") != nil && Providers.problem(with: "not a url") != nil)
        #expect(Providers.chatURL("https://api.openai.com/v1/")?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(Providers.chatURL("http://evil.example/v1") == nil)
    }
    @Test func modelListParsing() {
        let openai = #"{"data":[{"id":"gpt-6-luna"},{"id":"text-embedding-9"},{"id":"gpt-6-luna"},{"id":"whisper-2"}]}"#
        #expect(Providers.modelIDs(from: Data(openai.utf8)) == ["gpt-6-luna"])
        let gemini = #"{"data":[{"id":"models/gemini-3.6-flash"},{"id":"models/gemini-embedding-2"}]}"#
        #expect(Providers.modelIDs(from: Data(gemini.utf8)) == ["gemini-3.6-flash"])
        #expect(Providers.modelIDs(from: Data(#"{"models":[{"name":"qwen2.5vl:7b"}]}"#.utf8)) == ["qwen2.5vl:7b"])
        #expect(Providers.modelIDs(from: Data(#"{"data":[{"id":"embed-only"}]}"#.utf8)) == ["embed-only"])
        #expect(Providers.modelIDs(from: Data("nope".utf8)).isEmpty)
    }
}
