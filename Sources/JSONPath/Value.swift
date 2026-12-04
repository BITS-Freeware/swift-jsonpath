// A JSON value (RFC 8259) as used by JSONPath (RFC 9535).
//
// Objects keep their member order. Numbers keep their exact value:
// integers in the I-JSON range (RFC 7493) are stored as `Int64`,
// everything else as `Double`.

/// A JSON number.
///
/// Integers in the I-JSON range (RFC 7493, `-(2^53)+1` ... `2^53-1`)
/// are stored exactly as `Int64`; all other numbers are `Double`.
public struct Number: Equatable, Hashable, Sendable {
    public enum Storage: Equatable, Hashable, Sendable {
        case int(Int64)
        case double(Double)
    }

    public let storage: Storage

    public init(_ storage: Storage) {
        self.storage = storage
    }

    /// The exact integer value, if the number is an integer that fits
    /// in `Int64` (always true for `.int` storage).
    public var intValue: Int64? {
        switch storage {
        case .int(let i):
            return i
        case .double(let d):
            guard d.isFinite, d == d.rounded() else { return nil }
            return Int64(exactly: d)
        }
    }

    /// The value as a `Double`. Integer storage converts exactly
    /// because I-JSON integers fit in a `Double`.
    public var doubleValue: Double {
        switch storage {
        case .int(let i):
            return Double(i)
        case .double(let d):
            return d
        }
    }
}

extension Number {
    // RFC 9535 2.3.5.2.2: numbers compare by value, so 1 == 1.0.
    public static func == (lhs: Number, rhs: Number) -> Bool {
        switch (lhs.storage, rhs.storage) {
        case (.int(let a), .int(let b)):
            return a == b
        case (.int(let a), .double(let b)):
            return Double(a) == b
        case (.double(let a), .int(let b)):
            return a == Double(b)
        case (.double(let a), .double(let b)):
            return a == b
        }
    }

    public func hash(into hasher: inout Hasher) {
        // Hash by value so equal numbers hash equally.
        hasher.combine(doubleValue)
    }
}

/// A JSON value.
public enum Value: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Number)
    case string(String)
    case array([Value])
    /// Object members in document order.
    case object([(String, Value)])

    public static func == (lhs: Value, rhs: Value) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null):
            return true
        case (.bool(let a), .bool(let b)):
            return a == b
        case (.number(let a), .number(let b)):
            return a == b
        case (.string(let a), .string(let b)):
            return a.hasSameScalars(as: b)
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return false }
            for (x, y) in zip(a, b) where x != y { return false }
            return true
        case (.object(let a), .object(let b)):
            // RFC 9535 2.3.5.2.2: objects are equal when they have
            // the same members; member order is not significant.
            guard a.count == b.count else { return false }
            for (name, value) in a {
                guard let other = b.first(where: { $0.0.hasSameScalars(as: name) }) else {
                    return false
                }
                if value != other.1 { return false }
            }
            return true
        default:
            return false
        }
    }
}

extension Value: Hashable {
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .null:
            hasher.combine(0)
        case .bool(let b):
            hasher.combine(1)
            hasher.combine(b)
        case .number(let n):
            hasher.combine(2)
            hasher.combine(n)
        case .string(let s):
            hasher.combine(3)
            hasher.combine(s)
        case .array(let a):
            hasher.combine(4)
            hasher.combine(a)
        case .object(let a):
            hasher.combine(5)
            // Hash in sorted order so member order is not significant.
            for (name, value) in a.sorted(by: { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }) {
                hasher.combine(name)
                hasher.combine(value)
            }
        }
    }
}

extension String {
    /// RFC 9535 string equality: the same sequence of Unicode scalar
    /// values, with no normalization. Swift's `==` instead uses canonical
    /// equivalence, which treats "\u{E9}" and "e\u{301}" as equal.
    func hasSameScalars(as other: String) -> Bool {
        // Equal scalars imply canonical equivalence, so `==` (fast for
        // the usual ASCII/NFC strings) rules out most mismatches first.
        self == other && utf8.elementsEqual(other.utf8)
    }
}
