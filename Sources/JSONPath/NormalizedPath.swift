// Normalized JSONPath locations (RFC 9535 section 2.7).
//
// A normalized path names a single location in a document using only
// member and index steps, in the `$['a'][0]` form. Every result node
// carries the normalized path of the node it names. The escaping rules
// for member names are exactly the JSON string escapes, plus a single
// quote escaped as `\'`.

/// A location in a document, as a sequence of member and index steps.
/// The empty path (no steps) is the document root, rendered as `$`.
public struct NormalizedPath: Equatable, Hashable, Sendable, CustomStringConvertible {
    /// One step of a normalized path.
    public enum Step: Equatable, Hashable, Sendable {
        /// A member of an object, rendered `$['name']`.
        case member(String)
        /// An element of an array, rendered `$[index]`.
        case index(Int64)

        /// Member names compare by Unicode scalars, as in RFC 9535.
        public static func == (lhs: Step, rhs: Step) -> Bool {
            switch (lhs, rhs) {
            case (.member(let a), .member(let b)): return a.hasSameScalars(as: b)
            case (.index(let a), .index(let b)): return a == b
            default: return false
            }
        }

        public func hash(into hasher: inout Hasher) {
            switch self {
            case .member(let name): hasher.combine(ScalarKey(name))
            case .index(let i): hasher.combine(i)
            }
        }
    }

    /// The steps, in order from the root.
    public let steps: [Step]

    /// Creates a path from its steps.
    public init(steps: [Step]) {
        self.steps = steps
    }

    /// The path of the document root.
    public static let root = NormalizedPath(steps: [])

    /// Appends a step, returning a new path.
    public func appending(_ step: Step) -> NormalizedPath {
        NormalizedPath(steps: steps + [step])
    }

    public var description: String { string }

    /// Renders the path in the normalized `$['a'][0]` form.
    public var string: String {
        var s = "$"
        for step in steps {
            switch step {
            case .member(let name):
                s += "['" + Self.escapeName(name) + "']"
            case .index(let i):
                s += "[" + String(i) + "]"
            }
        }
        return s
    }

    /// Applies the path to a document and returns the value at that
    /// location, or `nil` if the path does not resolve (a step that
    /// does not exist, or a step applied to the wrong kind of value).
    public func value(in document: JSONValue) -> JSONValue? {
        var current = document
        for step in steps {
            switch step {
            case .member(let name):
                guard case .object(let members) = current else { return nil }
                guard let next = members.first(where: { $0.0.hasSameScalars(as: name) })?.1 else {
                    return nil
                }
                current = next
            case .index(let i):
                guard case .array(let elements) = current else { return nil }
                let length = Int64(elements.count)
                let resolved = i < 0 ? length + i : i
                guard resolved >= 0 && resolved < length else { return nil }
                current = elements[Int(resolved)]
            }
        }
        return current
    }

    // MARK: - Parsing

    /// Parses a normalized path string into its steps. Returns `nil` if
    /// the string is not a normalized path. A location has only one, so
    /// `$["a"]` or an escape that is not needed is refused.
    public init?(string: String) {
        // An ArraySlice, so `removeFirst()` is O(1) rather than O(n).
        var chars = ArraySlice(string.unicodeScalars)
        guard let first = chars.first, first.value == 0x24 else { return nil } // $
        chars.removeFirst()
        var steps: [Step] = []
        while !chars.isEmpty {
            guard chars[chars.startIndex].value == 0x5B else { return nil } // [
            chars.removeFirst()
            if chars.isEmpty { return nil }
            if chars[chars.startIndex].value == 0x27 {
                // A member step: ['...'].
                chars.removeFirst()
                var name = ""
                var closed = false
                while !chars.isEmpty {
                    let c = chars.removeFirst()
                    if c.value == 0x27 { // '
                        closed = true
                        break
                    }
                    if c.value == 0x5C { // backslash
                        guard !chars.isEmpty else { return nil }
                        let esc = chars.removeFirst()
                        switch esc.value {
                        case 0x27: name.unicodeScalars.append(Unicode.Scalar(0x27)!) // '
                        case 0x22: name.unicodeScalars.append(Unicode.Scalar(0x22)!) // "
                        case 0x5C: name.unicodeScalars.append(Unicode.Scalar(0x5C)!) // \
                        case 0x62: name.unicodeScalars.append(Unicode.Scalar(0x08)!) // b
                        case 0x66: name.unicodeScalars.append(Unicode.Scalar(0x0C)!) // f
                        case 0x6E: name.unicodeScalars.append(Unicode.Scalar(0x0A)!) // n
                        case 0x72: name.unicodeScalars.append(Unicode.Scalar(0x0D)!) // r
                        case 0x74: name.unicodeScalars.append(Unicode.Scalar(0x09)!) // t
                        case 0x75: // u
                            guard chars.count >= 4,
                                  chars.prefix(4).allSatisfy({ $0.isASCIIHexDigit }) else { return nil }
                            let hex = String(chars.prefix(4).map { Character($0) })
                            guard let code = UInt32(hex, radix: 16),
                                  let scalar = Unicode.Scalar(code) else { return nil }
                            chars.removeFirst(4)
                            name.unicodeScalars.append(scalar)
                        default:
                            return nil
                        }
                    } else {
                        name.unicodeScalars.append(c)
                    }
                }
                guard closed else { return nil }
                guard !chars.isEmpty, chars[chars.startIndex].value == 0x5D else { return nil } // ]
                chars.removeFirst()
                steps.append(.member(String(name)))
            } else {
                // An index step: [integer].
                var digits = ""
                while !chars.isEmpty, chars[chars.startIndex].value != 0x5D {
                    digits.unicodeScalars.append(chars.removeFirst())
                }
                guard !chars.isEmpty, chars[chars.startIndex].value == 0x5D else { return nil } // ]
                chars.removeFirst()
                // A non-negative integer without sign or leading zeros.
                guard digits.unicodeScalars.allSatisfy({ $0.isASCIIDigit }),
                      digits == "0" || !digits.hasPrefix("0"),
                      let i = Int64(digits) else { return nil }
                steps.append(.index(i))
            }
        }
        self.init(steps: steps)
        guard self.string.hasSameScalars(as: string) else { return nil }
    }

    // MARK: - Escaping

    /// Escapes a member name for use inside a normalized path's
    /// `['...']` step.
    private static func escapeName(_ name: String) -> String {
        var s = ""
        for scalar in name.unicodeScalars {
            switch scalar.value {
            case 0x27: s += "\\'"           // '
            case 0x5C: s += "\\\\"          // \
            case 0x08: s += "\\b"
            case 0x0C: s += "\\f"
            case 0x0A: s += "\\n"
            case 0x0D: s += "\\r"
            case 0x09: s += "\\t"
            default:
                if scalar.value < 0x20 {
                    s += String(format: "\\u%04x", scalar.value)
                } else {
                    s.unicodeScalars.append(scalar)
                }
            }
        }
        return s
    }
}
