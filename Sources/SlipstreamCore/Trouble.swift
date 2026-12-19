import Foundation

/// What went wrong with the AI service, in words that say what to do about it. One plain sentence per cause, as Freefall does.
public enum Trouble {
    /// No waiting fixes an empty account, so this is said at once instead of being retried.
    public static func outOfCredit(_ detail: String) -> Bool {
        let d = detail.lowercased()
        return ["credit balance", "insufficient_quota", "billing", "exceeded your current quota", "insufficient balance"].contains(where: d.contains)
    }
    public static func http(_ status: Int, name: String, detail: String) -> String {
        let d = detail.lowercased()
        if status == 402 || outOfCredit(d) { return "Your \(name) account is out of credit. Add some on their website" }
        switch status {
        case 401: return "\(name) did not accept your key. Check it in Settings"
        case 403: return "Your \(name) key is not allowed to do this. Check it in Settings"
        case 404: return "\(name) does not know that model or address. Check it in Settings"
        case 408, 504: return "\(name) took too long to answer. Try again"
        case 413: return "That was too much for \(name) at once. Try a smaller request"
        case 429: return "Too many requests to \(name) right now. Wait a moment and try again"
        case 500...: return "\(name) is having trouble right now. Try again soon"
        default: return "\(name) error \(status): \(Secrets.scrub(detail))"
        }
    }
    public static func network(_ code: URLError.Code, name: String) -> String {
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: return "No internet connection"
        case .timedOut: return "\(name) took too long to answer. Try again"
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost: return "Cannot reach \(name). Check your connection, or its address in Settings"
        case .networkConnectionLost: return "The connection dropped. Try again"
        default: return "Could not connect to \(name). Try again"
        }
    }
}

/// Text from the AI before it is typed or drawn.
public enum Plain {
    /// Characters nobody can see can hide or reorder words. Line breaks, tabs and the joiner inside emoji stay.
    public static func visible(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { u in
            switch u.value {
            case 9, 10, 13: return true
            case 0..<32, 0x7F...0x9F, 0x200B, 0x202A...0x202E, 0x2060, 0x2066...0x2069, 0xFEFF: return false
            default: return true
            }
        }))
    }
    /// A label on the screen cannot be clicked, so a link is only its words.
    public static func label(_ s: String) -> String { visible(s).replacing(#/\[([^\]\n]+)\]\((?:[^()\s]|\([^()\s]*\))*\)/#) { $0.output.1 } }
}
