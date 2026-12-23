// JSON numbers, with every digit kept.

/// A JSON number.
///
/// Integers in the `Int64` range are stored exactly as `Int64`; all other
/// numbers are the nearest `Double`, together with their own text when the
/// `Double` alone would change them. Comparisons are by the exact value.
public struct JSONNumber: Equatable, Hashable, Sendable, CustomStringConvertible {
    public enum Storage: Equatable, Hashable, Sendable {
        case int(Int64)
        case double(Double)
    }

    public let storage: Storage
    /// Set when neither an `Int64` nor a `Double` holds the number.
    private let exact: ExactNumber?

    public init(_ storage: Storage) {
        self.init(storage, exact: nil)
    }

    private init(_ storage: Storage, exact: ExactNumber?) {
        self.storage = storage
        self.exact = exact
    }

    /// The number that `text` is in JSON. The caller has checked its grammar.
    init?(jsonText text: String) {
        if let i = Int64(text) {
            self.init(.int(i))
            return
        }
        guard let nearest = Double(text) else { return nil }
        // A `Double` holds any 15 digits, and here at least one character is
        // a "." or an "e" (or there are 19 digits). Only longer and tiny
        // numbers need a closer look.
        let isShort = text.utf8.count <= 16 && nearest.magnitude >= 1e-290
        self.init(.double(nearest), exact: isShort || !nearest.isFinite ? nil : ExactNumber(text: text, nearest: nearest))
    }

    /// The exact integer value, if the number is an integer that fits
    /// in `Int64` (always true for `.int` storage).
    public var intValue: Int64? {
        if let exact { return exact.digits.int64 }
        switch storage {
        case .int(let i): return i
        case .double(let d): return Int64(exactly: d)
        }
    }

    /// The value as a `Double`, the nearest one when none is exact.
    public var doubleValue: Double {
        switch storage {
        case .int(let i): return Double(i)
        case .double(let d): return d
        }
    }

    /// The number as JSON text, with every digit. A non-finite `Double`,
    /// which JSON cannot express, is written as `null`.
    public var text: String {
        if let exact { return exact.text }
        switch storage {
        case .int(let i): return String(i)
        case .double(let d):
            if !d.isFinite { return "null" }
            // Integral doubles have no fractional part.
            if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
            return String(d)
        }
    }

    public var description: String { text }

    // RFC 9535 2.3.5.2.2: numbers compare by value, so 1 == 1.0.
    public static func == (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        if let a = lhs.exact, let b = rhs.exact { return a.digits == b.digits }
        if lhs.exact != nil || rhs.exact != nil {
            // Only an integer that no `Double` holds can still be equal.
            guard let a = lhs.intValue, let b = rhs.intValue else { return false }
            return a == b
        }
        switch (lhs.storage, rhs.storage) {
        case (.int(let a), .int(let b)): return a == b
        case (.double(let a), .double(let b)): return a == b
        case (.int(let i), .double(let d)), (.double(let d), .int(let i)): return Int64(exactly: d) == i
        }
    }

    public func hash(into hasher: inout Hasher) {
        // Equal numbers have the same nearest `Double`.
        hasher.combine(doubleValue)
    }

    static func < (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        if case .int(let a) = lhs.storage, case .int(let b) = rhs.storage { return a < b }
        let (a, b) = (lhs.doubleValue, rhs.doubleValue)
        // Rounding keeps the order, so only equal ones need their digits.
        if a != b || !a.isFinite { return a < b }
        guard lhs != rhs, let x = DecimalDigits(lhs.text), let y = DecimalDigits(rhs.text) else { return false }
        return x < y
    }
}

/// A number that neither an `Int64` nor a `Double` holds.
private final class ExactNumber: Sendable {
    let text: String
    let digits: DecimalDigits

    /// Nil when `nearest` stands for the number: when it is written with
    /// the same digits, or is the same integer.
    init?(text: String, nearest: Double) {
        if text == String(nearest) { return nil }
        guard let digits = DecimalDigits(text), digits != DecimalDigits(String(nearest)) else { return nil }
        if let i = Int64(exactly: nearest), i == digits.int64 { return nil }
        self.text = text
        self.digits = digits
    }
}

/// A decimal number as `digits x 10^exponent`, with no zeros at either end
/// of `digits`, so that equal numbers have equal parts.
private struct DecimalDigits: Equatable, Sendable {
    let isNegative: Bool
    /// The digits, as ASCII. Empty for zero.
    let digits: [UInt8]
    let exponent: Int

    /// Nil when the exponent is too large to compute with.
    init?(_ text: String) {
        let parts = text.utf8.split(whereSeparator: { $0 == UInt8(ascii: "e") || $0 == UInt8(ascii: "E") })
        guard let number = parts.first else { return nil }
        var exponent = 0
        if parts.count > 1 {
            guard parts[1].count <= 12, let value = Int(Substring(parts[1])) else { return nil }
            exponent = value
        }
        var digits: [UInt8] = []
        var isFraction = false
        for byte in number {
            if byte == UInt8(ascii: ".") {
                isFraction = true
            } else if byte != UInt8(ascii: "-") {
                digits.append(byte)
                if isFraction { exponent -= 1 }
            }
        }
        while digits.last == UInt8(ascii: "0") {
            digits.removeLast()
            exponent += 1
        }
        self.digits = Array(digits.drop { $0 == UInt8(ascii: "0") })
        self.isNegative = number.first == UInt8(ascii: "-") && !digits.isEmpty
        self.exponent = digits.isEmpty ? 0 : exponent
    }

    /// The value, when it is an integer in range.
    var int64: Int64? {
        if digits.isEmpty { return 0 }
        guard exponent >= 0, digits.count + exponent <= 19 else { return nil }
        return Int64((isNegative ? "-" : "") + String(decoding: digits, as: UTF8.self) + String(repeating: "0", count: exponent))
    }

    /// For two numbers with the same nearest `Double`, which therefore have
    /// the same sign unless one is zero.
    static func < (a: DecimalDigits, b: DecimalDigits) -> Bool {
        if a.digits.isEmpty { return !b.digits.isEmpty && !b.isNegative }
        if b.digits.isEmpty { return a.isNegative }
        if a.isNegative != b.isNegative { return a.isNegative }
        let (small, large) = a.isNegative ? (b, a) : (a, b)
        let (m, n) = (small.digits.count + small.exponent, large.digits.count + large.exponent)
        return m != n ? m < n : small.digits.lexicographicallyPrecedes(large.digits)
    }
}
