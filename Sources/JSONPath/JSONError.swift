// Errors from the JSON reader.

/// An error from the JSON reader.
public struct JSONError: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The input ended in the middle of a value.
        case unexpectedEnd
        /// A character that cannot start or continue a value.
        case unexpectedCharacter
        /// A number that does not match the RFC 8259 grammar.
        case invalidNumber
        /// An escape sequence that is not one of `\" \\ \/ \b \f \n \r \t \uXXXX`.
        case invalidEscape
        /// A control character (U+0000 ... U+001F) inside a string.
        case unescapedControlCharacter
        /// The same member name appears twice in one object.
        case duplicateMemberName
        /// Input that is not valid UTF-8.
        case invalidUTF8
        /// A value where a different kind of value is required.
        case unexpectedValue
        /// Non-whitespace content after the top-level value.
        case trailingContent
        /// Arrays or objects nested deeper than the reader's depth limit.
        case nestingTooDeep
    }

    public let kind: Kind
    /// 1-based line number.
    public let line: Int
    /// 1-based column, in UTF-8 bytes from the start of the line.
    public let column: Int
    /// 0-based byte offset in the input.
    public let byteOffset: Int

    init(_ kind: Kind, line: Int, column: Int, byteOffset: Int) {
        self.kind = kind
        self.line = line
        self.column = column
        self.byteOffset = byteOffset
    }
}
