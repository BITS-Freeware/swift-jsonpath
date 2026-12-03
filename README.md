# swift-jsonpath

JSONPath (RFC 9535) for Swift: parse a query once, run it against any JSON
value, and get back the matching nodes with their normalized paths. Includes
the standard function extensions (`length`, `count`, `match`, `search`,
`value`) and I-Regexp (RFC 9485). No dependencies. Works on macOS, iOS and
Linux.

## Requirements

- Swift 5.9 or later
- macOS, iOS, or Linux (Foundation only)

## Usage

### Parse a query, evaluate it

```swift
import JSONPath

let document = try Value(data: Data(#"
{
  "store": {
    "book": [
      { "title": "A", "price": 8.95 },
      { "title": "B", "price": 12.99 }
    ]
  }
}
"#.utf8))

let query = try Query("$.store.book[*].title")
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
let cheap = try Query("$.store.book[?(@.price < 10)]")
let cheapBooks = try cheap.values(in: document)
// [{ "title": "A", "price": 8.95 }]

// A filter using the match function (I-Regexp):
let startsA = try Query("$.store.book[?match(@.title, 'A.*')]")
```

### Building a `Value`

```swift
// From strict JSON data (throws JSONError with byte offsets on bad input):
let v1 = try Value(data: Data("[1, 2, 3]".utf8))

// From a JSONSerialization object (throws FoundationError for unsupported
// types such as NSDate):
let v2 = try Value(json: ["a": 1, "b": [true, false]])

// From any Encodable:
struct Point: Encodable { let x: Int; let y: Int }
let v3 = try Value(encodable: Point(x: 1, y: 2))
```

### Decoding a single result

```swift
struct Book: Decodable { let title: String; let price: Double }

let one = try Query("$.store.book[0]").single(Book.self, in: document)
// one is a Book
```

`single` throws `FoundationError(.resultCount)` when the query selects zero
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

- `QueryError` — the query source is not a valid JSONPath query.
- `JSONError` — the JSON data is not valid JSON (carries line, column and
  byte offset).
- `FoundationError` — a Foundation bridge failure (`.unsupportedType` for a
  type `JSONSerialization` cannot write, `.resultCount` when `single` gets
  the wrong number of nodes).

## License

MIT. See `LICENSE`.
