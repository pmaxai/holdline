import Foundation

/// Small, fast, deterministic random number generator (SplitMix64).
/// Same seed, same sequence, on every platform.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform value in [0, 1).
    public mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    public mutating func chance(_ probability: Double) -> Bool {
        probability > 0 && unit() < probability
    }

    /// Uniform value in [lower, upper).
    public mutating func range(_ lower: Double, _ upper: Double) -> Double {
        lower + (upper - lower) * unit()
    }
}

/// Stable 64-bit hash for strings (FNV-1a), used to seed daily content.
public func stableHash(_ string: String) -> UInt64 {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in string.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x0000_0100_0000_01B3
    }
    return hash
}

/// Formats big numbers the way idle games do: 999, 1.2K, 3.4M, 5.6B, 7.8T,
/// then aa, ab, … az, ba, … for anything larger.
public enum BigNumber {
    private static let named = ["", "K", "M", "B", "T"]

    public static func suffix(forThousandsPower power: Int) -> String {
        if power < named.count { return named[power] }
        let index = power - named.count
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        let first = letters[min(index / 26, 25)]
        let second = letters[index % 26]
        return String([first, second])
    }

    public static func format(_ value: Double) -> String {
        guard value.isFinite else { return "∞" }
        if value < 0 { return "-" + format(-value) }
        if value < 1000 { return String(Int(value.rounded(.down))) }
        var power = 0
        var scaled = value
        while scaled >= 1000 && power < 4 + 26 * 26 {
            scaled /= 1000
            power += 1
        }
        let text: String
        if scaled < 100 {
            let truncated = (scaled * 10 + 1e-9).rounded(.down) / 10
            text = truncated == truncated.rounded(.down)
                ? String(Int(truncated))
                : String(format: "%.1f", truncated)
        } else {
            text = String(Int((scaled + 1e-9).rounded(.down)))
        }
        return text + suffix(forThousandsPower: power)
    }

    public static func format(_ value: Int) -> String {
        format(Double(value))
    }
}

/// Formats a duration in seconds as 4h 05m, 12m 30s or 45s.
public enum DurationText {
    public static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return "\(hours)h \(pad(minutes))m" }
        if minutes > 0 { return "\(minutes)m \(pad(secs))s" }
        return "\(secs)s"
    }
}

/// Calendar day key in the player's time zone, used for daily resets.
public struct DayKey: Codable, Hashable, Sendable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public var description: String { "\(pad(year, width: 4))-\(pad(month))-\(pad(day))" }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// Start of the next calendar day after `date`.
    public static func nextMidnight(after date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(86_400)
    }
}

/// Zero-pads a non-negative integer.
func pad(_ value: Int, width: Int = 2) -> String {
    let text = String(value)
    return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
}
