import Foundation

public struct ToolCall: @unchecked Sendable {
    public let id: String
    public let name: String
    public let toolset: String?
    public let input: [String: Any]?
}

public enum StreamEvent: @unchecked Sendable {
    case text(String)
    case note(String)
    case tool(ToolCall)
    case failed(String)
    case done
}

/// Rebuilds the assistant message from server-sent events. A tool call is
/// reported the moment its block closes, before the rest of the reply arrives.
public final class MessageAssembler {
    public private(set) var content: [[String: Any]] = []
    public private(set) var stopReason: String?
    public private(set) var usage: [String: Any] = [:]
    public private(set) var finished = false
    private var open: [Int: [String: Any]] = [:]
    private var partial: [Int: String] = [:]
    /// The reply opens with thinking instead of an answer.
    public static func startsThinking(_ data: Data) -> Bool {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], o["type"] as? String == "content_block_start" else { return false }
        return (o["content_block"] as? [String: Any])?["type"] as? String == "thinking"
    }
    public init() {}

    public func feed(_ data: Data) -> [StreamEvent] {
        guard let e = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let type = e["type"] as? String else { return [] }
        let index = e["index"] as? Int ?? -1
        switch type {
        case "message_start":
            if let u = (e["message"] as? [String: Any])?["usage"] as? [String: Any] { usage.merge(u) { $1 } }
        case "content_block_start":
            open[index] = e["content_block"] as? [String: Any]
            partial[index] = ""
        case "content_block_delta":
            guard let d = e["delta"] as? [String: Any] else { return [] }
            switch d["type"] as? String {
            case "text_delta":
                let t = d["text"] as? String ?? ""
                append(index, "text", t)
                return [.text(t)]
            case "thinking_delta": append(index, "thinking", d["thinking"] as? String ?? "")
            case "signature_delta": append(index, "signature", d["signature"] as? String ?? "")
            case "input_json_delta": partial[index, default: ""] += d["partial_json"] as? String ?? ""
            default: break
            }
        case "content_block_stop":
            guard var block = open.removeValue(forKey: index) else { return [] }
            let json = partial.removeValue(forKey: index) ?? ""
            if block["type"] as? String == "tool_use" {
                var input: [String: Any]? = block["input"] as? [String: Any] ?? [:]
                if !json.isEmpty { input = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] }
                block["input"] = input ?? [:]
                content.append(block)
                return [.tool(ToolCall(id: block["id"] as? String ?? "", name: block["name"] as? String ?? "",
                                       toolset: block["toolset_name"] as? String, input: input))]
            }
            // The API rejects empty text blocks when they are sent back.
            if block["type"] as? String == "text", (block["text"] as? String ?? "").isEmpty { return [] }
            content.append(block)
            if block["type"] as? String == "thinking", let t = block["thinking"] as? String, !t.isEmpty { return [.note(t)] }
        case "message_delta":
            if let d = e["delta"] as? [String: Any], let r = d["stop_reason"] as? String { stopReason = r }
            if let u = e["usage"] as? [String: Any] { usage.merge(u) { $1 } }
        case "message_stop":
            finished = true
            return [.done]
        case "error":
            return [.failed((e["error"] as? [String: Any])?["message"] as? String ?? "Stream error")]
        default: break
        }
        return []
    }

    private func append(_ i: Int, _ key: String, _ s: String) {
        let before = open[i]?[key] as? String ?? ""
        open[i]?[key] = before + s
    }
}
