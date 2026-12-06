// Evaluation of a parsed query against a JSON document (RFC 9535).
//
// Every result node carries the normalized path (section 2.7) of the
// node it names. The traversal threads a `NormalizedPath` down through
// each step so a result always knows its own location.

import Foundation

/// A single result node: a value and the normalized path of the node it
/// names.
public struct ResultNode: Sendable {
    /// The value at the result location.
    public let value: Value
    /// The normalized path of the result location.
    public let path: NormalizedPath
    init(value: Value, path: NormalizedPath) {
        self.value = value
        self.path = path
    }
}

extension Query {
    /// Evaluates the query against `document` and returns the result
    /// nodes in the order the query produces them. Each node carries its
    /// normalized path and its value.
    public func nodes(in document: Value) throws -> [(path: String, value: Value)] {
        try evaluate(in: document).map { ($0.path.string, $0.value) }
    }

    /// Evaluates the query against `document` and returns the result
    /// nodes in the order the query produces them.
    public func evaluate(in document: Value) throws -> [ResultNode] {
        var nodes: [ResultNode] = []
        try evaluateSegments(segments[...], on: document, root: document, path: .root, into: &nodes)
        return nodes
    }

    /// Convenience: the result values only.
    public func values(in document: Value) throws -> [Value] {
        try evaluate(in: document).map(\.value)
    }

    // MARK: - Segment evaluation

    /// Evaluates a sequence of segments against a starting value,
    /// appending the resulting nodes to `out`. `root` is the document
    /// root, used to resolve absolute (`$`) queries inside filters.
    /// `path` is the normalized path of `start`.
    /// `segments` is a slice so each level passes on its tail without
    /// copying it.
    func evaluateSegments(
        _ segments: ArraySlice<Segment>,
        on start: Value,
        root: Value,
        path: NormalizedPath,
        into out: inout [ResultNode]
    ) throws {
        guard !segments.isEmpty else {
            // The root `$` alone selects the whole document.
            out.append(ResultNode(value: start, path: path))
            return
        }
        let (head, tail) = (segments[segments.startIndex], segments.dropFirst())
        let selected = try select(head, from: start, root: root, path: path)
        for (childPath, node) in selected {
            if tail.isEmpty {
                out.append(ResultNode(value: node, path: childPath))
            } else {
                try evaluateSegments(tail, on: node, root: root, path: childPath, into: &out)
            }
        }
    }

    /// Applies one segment's selectors to a single value, returning the
    /// selected values with their normalized paths, in order.
    private func select(
        _ segment: Segment,
        from value: Value,
        root: Value,
        path: NormalizedPath
    ) throws -> [(NormalizedPath, Value)] {
        switch segment.kind {
        case .child:
            return try selectChild(segment.selectors, from: value, root: root, path: path)
        case .descendant:
            return try selectDescendant(segment.selectors, from: value, root: root, path: path)
        }
    }

    // MARK: - Child selection

    /// A child segment applies each selector to the current value and
    /// concatenates the results in selector order.
    private func selectChild(
        _ selectors: [Selector],
        from value: Value,
        root: Value,
        path: NormalizedPath
    ) throws -> [(NormalizedPath, Value)] {
        var result: [(NormalizedPath, Value)] = []
        for selector in selectors {
            result.append(contentsOf: try selectOne(selector, from: value, root: root, path: path))
        }
        return result
    }

    // MARK: - Descendant selection

    /// A descendant segment visits the current value and every value
    /// nested inside it, in document order, and applies the selectors to
    /// each visited value. The current value is visited first (RFC 9535
    /// 2.5.2.2: the descendant operator includes the node it is applied
    /// to).
    private func selectDescendant(
        _ selectors: [Selector],
        from value: Value,
        root: Value,
        path: NormalizedPath
    ) throws -> [(NormalizedPath, Value)] {
        var result: [(NormalizedPath, Value)] = []
        // Visit the current value first, then its descendants in
        // document order (depth-first, members/elements in order),
        // threading the path down so each visited value knows its
        // location.
        try visit(value, path: path) { v, vPath in
            result.append(contentsOf: try selectChild(selectors, from: v, root: root, path: vPath))
        }
        return result
    }

    /// Depth-first traversal in document order, calling `body` on every
    /// value including the root, passing each value's normalized path.
    private func visit(
        _ value: Value,
        path: NormalizedPath,
        _ body: (Value, NormalizedPath) throws -> Void
    ) rethrows {
        try body(value, path)
        switch value {
        case .array(let elements):
            for (i, element) in elements.enumerated() {
                try visit(element, path: path.appending(.index(Int64(i))), body)
            }
        case .object(let members):
            for (key, memberValue) in members {
                try visit(memberValue, path: path.appending(.member(key)), body)
            }
        default:
            break
        }
    }

    // MARK: - Single selector

    /// Applies one selector to one value, returning the selected values
    /// with their normalized paths.
    private func selectOne(
        _ selector: Selector,
        from value: Value,
        root: Value,
        path: NormalizedPath
    ) throws -> [(NormalizedPath, Value)] {
        switch selector {
        case .name(let name):
            return selectName(name, from: value, path: path)
        case .wildcard:
            return selectWildcard(from: value, path: path)
        case .index(let index):
            return selectIndex(index, from: value, path: path)
        case .slice(let start, let end, let step):
            return selectSlice(start, end, step, from: value, path: path)
        case .filter(let expr):
            return try selectFilter(expr, from: value, root: root, path: path)
        }
    }

    // MARK: - Name

    /// A name selector selects the member of an object with that name.
    /// On a non-object it selects nothing.
    private func selectName(
        _ name: String,
        from value: Value,
        path: NormalizedPath
    ) -> [(NormalizedPath, Value)] {
        guard case .object(let members) = value else { return [] }
        return members
            .filter { $0.0.hasSameScalars(as: name) }
            .map { (path.appending(.member(name)), $0.1) }
    }

    // MARK: - Wildcard

    /// A wildcard selects every element of an array, or every member
    /// value of an object. On a scalar it selects nothing.
    private func selectWildcard(
        from value: Value,
        path: NormalizedPath
    ) -> [(NormalizedPath, Value)] {
        switch value {
        case .array(let elements):
            return elements.enumerated().map { (path.appending(.index(Int64($0.offset))), $0.element) }
        case .object(let members):
            return members.map { (path.appending(.member($0.0)), $0.1) }
        default:
            return []
        }
    }

    // MARK: - Index

    /// An index selector selects the element of an array at that index.
    /// Negative indexes count from the end. Out-of-range indexes select
    /// nothing. On a non-array it selects nothing. The result path uses
    /// the resolved (non-negative) index.
    private func selectIndex(
        _ index: Int64,
        from value: Value,
        path: NormalizedPath
    ) -> [(NormalizedPath, Value)] {
        guard case .array(let elements) = value else { return [] }
        let length = Int64(elements.count)
        let resolved: Int64
        if index < 0 {
            resolved = length + index
        } else {
            resolved = index
        }
        guard resolved >= 0 && resolved < length else { return [] }
        return [(path.appending(.index(resolved)), elements[Int(resolved)])]
    }

    // MARK: - Slice

    /// A slice selector selects a range of an array using the normative
    /// algorithm of RFC 9535 section 2.3.4.2.2. On a non-array it
    /// selects nothing. Each result path uses the resolved element index.
    private func selectSlice(
        _ start: Int64?,
        _ end: Int64?,
        _ step: Int64?,
        from value: Value,
        path: NormalizedPath
    ) -> [(NormalizedPath, Value)] {
        guard case .array(let elements) = value else { return [] }
        let length = Int64(elements.count)
        // An empty array has no elements to select.
        guard length > 0 else { return [] }

        let resolvedStep: Int64
        if let s = step {
            resolvedStep = s
        } else {
            resolvedStep = 1
        }

        // Step 0 selects nothing.
        guard resolvedStep != 0 else { return [] }

        var result: [(NormalizedPath, Value)] = []
        if resolvedStep > 0 {
            // Default start = 0, default end = length.
            var s = start ?? 0
            var e = end ?? length
            // Normalize explicit negative indices.
            if s < 0 { s = length + s }
            if e < 0 { e = length + e }
            // Clamp to the valid range.
            s = max(s, 0)
            s = min(s, length)
            e = max(e, 0)
            e = min(e, length)
            var i = s
            while i < e {
                result.append((path.appending(.index(i)), elements[Int(i)]))
                i += resolvedStep
            }
        } else {
            // Default start = length - 1, default end = -1 (means "to the
            // start"). The default end is NOT normalized: it is a sentinel
            // meaning "stop before index 0".
            var s = start ?? (length - 1)
            var e = end ?? -1
            // Normalize explicit negative indices, but not the default end.
            if s < 0 { s = length + s }
            if e < 0 && end != nil { e = length + e }
            // Clamp to the valid range.
            s = min(s, length - 1)
            s = max(s, 0)
            e = max(e, -1)
            e = min(e, length - 1)
            var i = s
            while i > e {
                result.append((path.appending(.index(i)), elements[Int(i)]))
                i += resolvedStep
            }
        }
        return result
    }
}
