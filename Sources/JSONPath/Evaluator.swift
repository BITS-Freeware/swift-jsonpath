// Evaluation of a parsed query against a JSON document (RFC 9535).
//
// Nodes are passed on one at a time, in the order of the result, so a test
// that needs only the first one stops there.

/// A single result node: a value and the normalized path of the node it
/// names.
public struct JSONPathNode: Equatable, Hashable, Sendable {
    /// The value at the result location.
    public let value: JSONValue
    /// The normalized path of the result location.
    public let path: NormalizedPath
    init(value: JSONValue, path: NormalizedPath) {
        self.value = value
        self.path = path
    }
}

extension JSONPathQuery {
    /// Evaluates the query against `document` and returns the result
    /// nodes in the order the query produces them. Each node carries its
    /// normalized path and its value.
    public func nodes(in document: JSONValue) throws -> [(path: String, value: JSONValue)] {
        try evaluate(in: document).map { ($0.path.string, $0.value) }
    }

    /// Evaluates the query against `document` and returns the result
    /// nodes in the order the query produces them.
    public func evaluate(in document: JSONValue) throws -> [JSONPathNode] {
        var nodes: [JSONPathNode] = []
        _ = Evaluator(root: document).run(segments[...], on: Node(value: document, location: .root)) { node in
            nodes.append(JSONPathNode(value: node.value, path: NormalizedPath(steps: node.location?.steps ?? [])))
            return true
        }
        return nodes
    }

    /// Convenience: the result values only.
    public func values(in document: JSONValue) throws -> [JSONValue] {
        var values: [JSONValue] = []
        _ = Evaluator(root: document).run(segments[...], on: Node(value: document, location: nil)) { node in
            values.append(node.value)
            return true
        }
        return values
    }
}

/// Where a node is, as a link to its parent, so that going one step down
/// does not copy the steps before it.
final class Location {
    private let parent: Location?
    private let step: NormalizedPath.Step?

    private init(parent: Location?, step: NormalizedPath.Step?) {
        self.parent = parent
        self.step = step
    }

    static var root: Location { Location(parent: nil, step: nil) }

    func appending(_ step: NormalizedPath.Step) -> Location {
        Location(parent: self, step: step)
    }

    var steps: [NormalizedPath.Step] {
        var steps: [NormalizedPath.Step] = []
        var current: Location? = self
        while let location = current {
            if let step = location.step { steps.append(step) }
            current = location.parent
        }
        return steps.reversed()
    }
}

/// A value on its way through the segments. Without a location, no path is
/// kept, as in the queries of a filter.
struct Node {
    let value: JSONValue
    let location: Location?

    func child(_ value: JSONValue, at step: @autoclosure () -> NormalizedPath.Step) -> Node {
        Node(value: value, location: location?.appending(step()))
    }
}

/// One evaluation of a query against one document.
final class Evaluator {
    let root: JSONValue
    /// The results of the filter queries that start at `$`, which are the
    /// same for every node that a filter tests. By `JSONPathQuery.Subquery.id`.
    var absoluteResults: [Int: [JSONValue]] = [:]

    init(root: JSONValue) {
        self.root = root
    }

    /// Takes a node and says whether it wants more.
    typealias Receiver = (Node) -> Bool

    /// Applies `segments` to `node` and passes each resulting node to
    /// `receiver`. Returns false when it was told to stop.
    func run(_ segments: ArraySlice<JSONPathQuery.Segment>, on node: Node, _ receiver: Receiver) -> Bool {
        guard let segment = segments.first else { return receiver(node) }
        let rest = segments.dropFirst()
        func next(_ child: Node) -> Bool {
            rest.isEmpty ? receiver(child) : run(rest, on: child, receiver)
        }
        switch segment.kind {
        case .child: return select(segment.selectors, from: node, next)
        case .descendant: return visit(node) { select(segment.selectors, from: $0, next) }
        }
    }

    /// Passes on `node` and everything nested in it: parents before their
    /// children, and children in document order (RFC 9535 2.5.2.2).
    private func visit(_ node: Node, _ receiver: Receiver) -> Bool {
        guard receiver(node) else { return false }
        return children(of: node) { child in
            switch child.value {
            case .array, .object: return visit(child, receiver)
            default: return true // Selectors select nothing from these.
            }
        }
    }

    /// Passes on the elements of an array, or the member values of an
    /// object, in document order.
    private func children(of node: Node, _ receiver: Receiver) -> Bool {
        switch node.value {
        case .array(let elements):
            for (i, element) in elements.enumerated() {
                guard receiver(node.child(element, at: .index(Int64(i)))) else { return false }
            }
        case .object(let members):
            for (name, value) in members {
                guard receiver(node.child(value, at: .member(name))) else { return false }
            }
        default:
            break
        }
        return true
    }

    private func select(_ selectors: [JSONPathQuery.Selector], from node: Node, _ receiver: Receiver) -> Bool {
        for selector in selectors {
            guard select(selector, from: node, receiver) else { return false }
        }
        return true
    }

    /// Applies one selector. One that does not fit the kind of value, such
    /// as a name on an array, selects nothing.
    private func select(_ selector: JSONPathQuery.Selector, from node: Node, _ receiver: Receiver) -> Bool {
        switch selector {
        case .name(let name):
            guard case .object(let members) = node.value,
                  let member = members.first(where: { $0.0.hasSameScalars(as: name) }) else { return true }
            return receiver(node.child(member.1, at: .member(name)))
        case .wildcard:
            return children(of: node, receiver)
        case .index(let index):
            guard case .array(let elements) = node.value else { return true }
            // A negative index counts from the end.
            let position = index < 0 ? Int64(elements.count) + index : index
            guard elements.indices.contains(Int(position)) else { return true }
            return receiver(node.child(elements[Int(position)], at: .index(position)))
        case .slice(let start, let end, let step):
            guard case .array(let elements) = node.value else { return true }
            for i in Self.slice(start, end, step, count: Int64(elements.count)) {
                guard receiver(node.child(elements[Int(i)], at: .index(i))) else { return false }
            }
            return true
        case .filter(let expression):
            return children(of: node) { child in
                test(expression, on: child.value) ? receiver(child) : true
            }
        }
    }

    /// The positions a slice selects, by the algorithm of RFC 9535
    /// 2.3.4.2.2.
    private static func slice(_ start: Int64?, _ end: Int64?, _ step: Int64?, count: Int64) -> StrideTo<Int64> {
        let step = step ?? 1
        func normalized(_ i: Int64) -> Int64 { i >= 0 ? i : count + i }
        func clamped(_ i: Int64, _ low: Int64, _ high: Int64) -> Int64 { min(max(i, low), high) }
        if step > 0 {
            return stride(from: clamped(normalized(start ?? 0), 0, count), to: clamped(normalized(end ?? count), 0, count), by: Int(step))
        } else if step < 0 {
            return stride(from: clamped(normalized(start ?? count - 1), -1, count - 1),
                          to: clamped(end.map(normalized) ?? -1, -1, count - 1), by: Int(step))
        }
        // A step of 0 selects nothing.
        return stride(from: 0, to: 0, by: 1)
    }
}
