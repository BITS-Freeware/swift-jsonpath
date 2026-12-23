// Foundation bridges: build a `JSONValue` from `Data`, from
// `JSONSerialization` objects and from `Encodable` types, and decode a
// single result into a `Decodable` type.
//
// The strict `JSONReader` remains the exact path; these helpers are
// conveniences for code that already has Foundation objects.

import Foundation

// MARK: - Value from Data

extension JSONValue {
    /// Parses `data` as JSON (RFC 8259) into a `JSONValue`.
    ///
    /// This is the same reader the library uses everywhere else. It applies
    /// the I-JSON (RFC 7493) restrictions that RFC 8259 leaves optional:
    /// duplicate member names and unpaired surrogate escapes are rejected.
    /// Numbers keep every digit, and nesting deeper than `maxDepth`
    /// throws `JSONError` with kind `.nestingTooDeep`.
    public init(data: Data) throws {
        self = try JSONReader().parse(data)
    }

    /// Parses `data` like `init(data:)`, with a custom nesting limit.
    public init(data: Data, maxDepth: Int) throws {
        self = try JSONReader(maxDepth: maxDepth).parse(data)
    }
}

// MARK: - Value from JSONSerialization objects

extension JSONValue {
    /// Builds a `JSONValue` from a JSON object produced by
    /// `JSONSerialization.jsonObject(with:)`.
    ///
    /// The input is serialized back to JSON text with
    /// `JSONSerialization` and parsed with the strict reader, so the
    /// result is identical to reading the original JSON document
    /// directly. This sidesteps the `NSNumber`/`Bool` bridging
    /// ambiguity (an integer `NSNumber` also bridges to `Bool` on Apple
    /// platforms).
    ///
    /// Accepted inputs are the same shapes `JSONSerialization` produces:
    /// `NSNull`, `Bool`, `String`, `NSNumber`, arrays and dictionaries
    /// with string keys. Anything else throws `JSONBridgingError`.
    ///
    /// Two caveats inherited from `JSONSerialization`:
    /// - Decimals are carried at `Double` precision, and a JSON `1.0`
    ///   becomes `.int(1)`, which compares equal to it (RFC 9535 compares
    ///   numbers by value).
    /// - Dictionary member order is unspecified, so object members are
    ///   stored sorted by key.
    public init(json: Any) throws {
        self = try JSONValue.fromJSON(json)
    }

    private static func fromJSON(_ any: Any) throws -> JSONValue {
        // `JSONSerialization.data(withJSONObject:)` raises an ObjC
        // exception (not a Swift error) for unsupported types such as
        // `NSDate`, so validate first and throw a proper error. The
        // value is wrapped in a one-element array because
        // `isValidJSONObject` only accepts top-level arrays and
        // dictionaries, not bare scalars.
        let wrapped: [Any] = [any]
        guard JSONSerialization.isValidJSONObject(wrapped) else {
            throw JSONBridgingError(.unsupportedType)
        }
        let data = try JSONSerialization.data(withJSONObject: wrapped, options: .sortedKeys)
        // One extra level for the wrapper array added above.
        let array = try JSONReader(maxDepth: JSONReader.defaultMaxDepth + 1).parse(data)
        guard case .array(let elements) = array, elements.count == 1 else {
            throw JSONBridgingError(.unsupportedType)
        }
        return elements[0].withoutFoundationDigits()
    }

    /// Undoes how Foundation on Apple platforms writes a `Double`: with 17
    /// digits, so `1.1` comes out as `1.1000000000000001`. This reader keeps
    /// every digit, and would make that a number other than `1.1`.
    fileprivate func withoutFoundationDigits() -> JSONValue {
        switch self {
        case .number(let number):
            return .number(number.withoutFoundationDigits())
        case .array(let elements):
            return .array(elements.map { $0.withoutFoundationDigits() })
        case .object(let members):
            return .object(members.map { ($0.0, $0.1.withoutFoundationDigits()) })
        case .null, .bool, .string:
            return self
        }
    }
}

/// An error from the Foundation bridges.
public struct JSONBridgingError: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A `JSONSerialization` object that is not a JSON value
        /// (for example an `NSDate` or a class instance).
        case unsupportedType
        /// The query did not select exactly one node.
        case resultCount(expected: Int, got: Int)
    }

    public let kind: Kind

    public init(_ kind: Kind) {
        self.kind = kind
    }
}

extension JSONNumber {
    /// The plain `Double`, when these are the 17 digits that Foundation
    /// writes for it. A `Decimal` with other digits keeps them.
    func withoutFoundationDigits() -> JSONNumber {
        let plain = JSONNumber(.double(doubleValue))
        guard self != plain, let written = JSONNumber(jsonText: String(format: "%.17g", doubleValue)) else { return self }
        return self == written ? plain : self
    }
}

// MARK: - Value from Encodable

extension JSONValue {
    /// Encodes `encodable` with `JSONEncoder` and parses the result with
    /// the strict reader.
    public init<T: Encodable>(encodable: T) throws {
        let data = try JSONEncoder().encode(encodable)
        self = try JSONValue(data: data).withoutFoundationDigits()
    }
}

// MARK: - Single result into Decodable

extension JSONPathQuery {
    /// Evaluates the query, requires exactly one result node, serializes
    /// its value to JSON and decodes it into `T`.
    ///
    /// Throws `JSONBridgingError.resultCount` when the query selects zero
    /// or more than one node.
    public func single<T: Decodable>(
        _ type: T.Type,
        in document: JSONValue
    ) throws -> T {
        let nodes = try evaluate(in: document)
        guard nodes.count == 1 else {
            throw JSONBridgingError(.resultCount(expected: 1, got: nodes.count))
        }
        let data = JSONSerializer().data(for: nodes[0].value)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - Minimal JSON writer

/// Writes a `JSONValue` back out as compact JSON text.
public struct JSONSerializer: Sendable {
    public init() {}

    public func data(for value: JSONValue) -> Data {
        var out = ""
        write(value, into: &out)
        return Data(out.utf8)
    }

    private func write(_ value: JSONValue, into out: inout String) {
        switch value {
        case .null:
            out += "null"
        case .bool(let b):
            out += b ? "true" : "false"
        case .number(let n):
            out += n.text
        case .string(let s):
            writeString(s, into: &out)
        case .array(let elements):
            out += "["
            for (i, element) in elements.enumerated() {
                if i > 0 { out += "," }
                write(element, into: &out)
            }
            out += "]"
        case .object(let members):
            out += "{"
            for (i, member) in members.enumerated() {
                if i > 0 { out += "," }
                writeString(member.0, into: &out)
                out += ":"
                write(member.1, into: &out)
            }
            out += "}"
        }
    }

    private func writeString(_ string: String, into out: inout String) {
        out += "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}
