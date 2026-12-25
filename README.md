# swift-jsonpath

JSONPath (RFC 9535) for Swift: parse a query once, run it against any JSON
value, and get back the matching nodes with their normalized paths. Includes
the standard function extensions (`length`, `count`, `match`, `search`,
`value`) and I-Regexp (RFC 9485). No dependencies. Works on macOS, iOS, and
Linux. It passes all 738 cases of the JSONPath Compliance Test Suite.

## Requirements

- Swift 5.10 or later
- macOS, iOS, or Linux (Foundation only)

## Installation

```swift
.package(url: "https://github.com/BITS-Freeware/swift-jsonpath.git", from: "0.2.0"),
// and in your target:
.product(name: "JSONPath", package: "swift-jsonpath"),
```

## Usage

### Parse a query, evaluate it

```swift
import JSONPath

let document = try JSONValue(data: Data(#"""
{
  "store": {
    "book": [
      { "title": "A", "price": 8.95 },
      { "title": "B", "price": 12.99 }
    ]
  }
}
"""#.utf8))

let query = try JSONPathQuery("$.store.book[*].title")
let titles = try query.values(in: document)   // [.string("A"), .string("B")]
```

### Result nodes with normalized paths

```swift
for node in try query.evaluate(in: document) {
    print(node.path.string)   // $['store']['book'][0]['title'], …
    print(node.value)
}

// Or the (path, value) pairs directly:
let pairs = try query.nodes(in: document)
```

### Filters and functions

```swift
// A filter with a comparison:
let cheap = try JSONPathQuery("$.store.book[?(@.price < 10)]")
let cheapBooks = try cheap.values(in: document)
// [{ "title": "A", "price": 8.95 }]

// A filter using the match function (I-Regexp):
let startsA = try JSONPathQuery("$.store.book[?match(@.title, 'A.*')]")
```

### Building a `JSONValue`

```swift
// From JSON data (throws JSONError with byte offsets on bad input):
let v1 = try JSONValue(data: Data("[1, 2, 3]".utf8))

// From a JSONSerialization object (throws FoundationError for unsupported
// types such as NSDate):
let v2 = try JSONValue(json: ["a": 1, "b": [true, false]])

// From any Encodable:
struct Point: Encodable { let x: Int; let y: Int }
let v3 = try JSONValue(encodable: Point(x: 1, y: 2))
```

### Decoding a single result

```swift
struct Book: Decodable { let title: String; let price: Double }

let one = try JSONPathQuery("$.store.book[0]").single(Book.self, in: document)
// one is a Book
```

`single` throws `JSONBridgingError(.resultCount)` when the query selects zero
or more than one node.

### Normalized paths

A `NormalizedPath` can be parsed back from its string form and used to look a
value up in a document:

```swift
if let path = NormalizedPath(string: "$['store']['book'][0]['title']") {
    let value = path.value(in: document)   // .string("A")
}
```

### Serializing back to JSON

```swift
let data = JSONSerializer().data(for: document)
```

## Errors

- `JSONPathError` — the query source is not a valid JSONPath query.
- `JSONError` — the JSON data is not valid JSON (carries line, column, and
  byte offset).
- `JSONBridgingError` — a Foundation bridge failure (`.unsupportedType` for a
  type `JSONSerialization` cannot write, `.resultCount` when `single` gets
  the wrong number of nodes).

## Web Pages

- [swift-jsonpath on bristleconeit.com](https://bristleconeit.com/freeware/swift-jsonpath/): what it does, how to install it, and the release notes

## License

MIT. See `LICENSE`.

## Limits and strictness

- **Nesting depth.** Documents (`JSONValue(data:maxDepth:)`, `JSONReader(maxDepth:)`)
  nest at most 512 levels by default and queries
  (`JSONPathQuery(_:maxNestingDepth:)`) at most 256. Deeper input throws
  `JSONError` (`.nestingTooDeep`) or `JSONPathError.nestingTooDeep` instead of
  overflowing the stack.
- **JSON reader.** It follows RFC 8259 plus two I-JSON (RFC 7493) rules that
  RFC 8259 leaves optional: duplicate member names and unpaired surrogate
  escapes (such as `"\ud800"`) are rejected.
- **Regular expressions.** `match` and `search` accept only the I-Regexp
  (RFC 9485) grammar. A pattern outside it (`\d`, lookahead, backreferences,
  lazy quantifiers, inline flags) is invalid, and an invalid pattern
  makes the function return false, as RFC 9535 requires. Patterns run on a
  non-backtracking matcher, so match time is linear in the input and cannot
  blow up on patterns like `(a+)+$`; it grows with input length times
  pattern size, and patterns that compile to more than 10,000 instructions
  (large counted repetitions) are treated as invalid. `^` and `$` are
  accepted as start and end assertions, as the compliance suite expects; see
  `docs/decisions/0003-iregexp-engine.md`.
- **Numbers** keep every digit and compare by their exact value, also beyond
  2^53 and `Int64`. One beyond the range of `Double` in a document is an error.
- **Whitespace.** RFC 9535 allows none inside the brackets of a query in a
  comparison (`@[ 'a' ] == 1`). It is accepted here, as in every other place.
- **Strings.** Strings and member names compare as sequences of Unicode
  scalars, with no normalization (RFC 9535): `"\u00e9"` and `"e\u0301"`
  are different names.
