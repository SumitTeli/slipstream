import Foundation

public enum Stats {
    /// Nearest-rank percentile.
    public static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s[min(s.count - 1, max(0, Int((p / 100 * Double(s.count)).rounded(.up)) - 1))]
    }
    public static func table(_ samples: [String: [Double]]) -> String {
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : String(repeating: " ", count: n - s.count) + s }
        var out = "metric".padding(toLength: 28, withPad: " ", startingAt: 0) + pad("n", 6) + pad("p50 ms", 10) + pad("p95 ms", 10) + "\n"
        for k in samples.keys.sorted() {
            let v = samples[k]!
            out += k.padding(toLength: 28, withPad: " ", startingAt: 0) + pad("\(v.count)", 6)
                + pad(String(format: "%.1f", percentile(v, 50) ?? 0), 10) + pad(String(format: "%.1f", percentile(v, 95) ?? 0), 10) + "\n"
        }
        return out
    }
}
