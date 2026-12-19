import Foundation

/// The conversation kept for "now open the second one". Old pictures and control lists are dropped:
/// they make every later request slower, and nothing on them is true any more.
/// The thinking goes with them: the API refuses thinking whose earlier messages have changed.
public enum History {
    public static func light(_ messages: [[String: Any]]) -> [[String: Any]] {
        messages.map { m in
            guard let blocks = m["content"] as? [[String: Any]] else { return m }
            var m = m
            let kept = blocks.filter { !["thinking", "redacted_thinking"].contains($0["type"] as? String) }
            m["content"] = (kept.isEmpty ? [["type": "text", "text": "(nothing said)"]] : kept).map { b -> [String: Any] in
                guard b["type"] as? String == "tool_result", let inner = b["content"] as? [[String: Any]] else { return thin(b) }
                var b = b
                b["content"] = inner.map(thin)
                return b
            }
            return m
        }
    }
    private static func thin(_ b: [String: Any]) -> [String: Any] {
        if b["type"] as? String == "image" { return ["type": "text", "text": "(an earlier picture of the screen)"] }
        if let t = b["text"] as? String, t.hasPrefix("<screen_elements") { return ["type": "text", "text": "(an earlier list of controls)"] }
        return b
    }
}
