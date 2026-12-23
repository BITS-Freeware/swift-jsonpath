// A JSON value (RFC 8259) as used by JSONPath (RFC 9535).
//
// Objects keep their member order, and numbers every digit.

/// A JSON value.
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(JSONNumber)
    case string(String)
    case array([JSONValue])
    /// Object members in document order.
    case object([(String, JSONValue)])

    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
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
            if a.count <= 8 {
                for (name, value) in a {
                    guard let other = b.first(where: { $0.0.hasSameScalars(as: name) }), value == other.1 else { return false }
                }
                return true
            }
            // Members are mostly in the same order; an index finds the rest.
            var index: [ScalarKey: Int]?
            for (i, (name, value)) in a.enumerated() {
                if b[i].0.hasSameScalars(as: name) {
                    if value != b[i].1 { return false }
                    continue
                }
                let positions = index ?? Dictionary(
                    b.enumerated().map { (ScalarKey($1.0), $0) }, uniquingKeysWith: { first, _ in first })
                index = positions
                guard let j = positions[ScalarKey(name)], value == b[j].1 else { return false }
            }
            return true
        default:
            return false
        }
    }
}

extension JSONValue: Hashable {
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

/// A dictionary key that is equal only to the same Unicode scalars.
struct ScalarKey: Hashable {
    private let string: String

    init(_ string: String) {
        self.string = string
    }

    static func == (lhs: ScalarKey, rhs: ScalarKey) -> Bool {
        lhs.string.hasSameScalars(as: rhs.string)
    }

    func hash(into hasher: inout Hasher) {
        var string = string
        string.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
}
