// Evaluation of a parsed query against a JSON document (RFC 9535).
//
// M3 implements child and descendant segments with name, wildcard, index
// and slice selectors. Filters and function calls are not evaluated yet;
// they throw `QueryError.notImplemented`.

import Foundation

/// A single result node: a value and (later) its normalized path.
/// M3 returns values only; paths arrive in M6.
public struct ResultNode {
    public let value: Value
    init(value: Value) {
        self.value = value
    }
}

extension Query {
    /// Evaluates the query against `document` and returns the result
    /// nodes in the order the query produces them.
    ///
    /// - Throws: `QueryError.notImplemented` if the query contains a
    ///   filter or function selector (M4/M5).
    public func evaluate(in document: Value) throws -> [ResultNode] {
        var nodes: [ResultNode] = []
        try evaluateSegments(segments, on: document, root: document, into: &nodes)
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
    func evaluateSegments(
        _ segments: [Segment],
        on start: Value,
        root: Value,
        into out: inout [ResultNode]
    ) throws {
        guard !segments.isEmpty else {
            // The root `$` alone selects the whole document.
            out.append(ResultNode(value: start))
            return
        }
        let (head, tail) = (segments[0], Array(segments.dropFirst()))
        let selected = try select(head, from: start, root: root)
        for node in selected {
            if tail.isEmpty {
                out.append(ResultNode(value: node))
            } else {
                try evaluateSegments(tail, on: node, root: root, into: &out)
            }
        }
    }

    /// Applies one segment's selectors to a single value, returning the
    /// selected values in order.
    private func select(
        _ segment: Segment,
        from value: Value,
        root: Value
    ) throws -> [Value] {
        switch segment.kind {
        case .child:
            return try selectChild(segment.selectors, from: value, root: root)
        case .descendant:
            return try selectDescendant(segment.selectors, from: value, root: root)
        }
    }

    // MARK: - Child selection

    /// A child segment applies each selector to the current value and
    /// concatenates the results in selector order.
    private func selectChild(
        _ selectors: [Selector],
        from value: Value,
        root: Value
    ) throws -> [Value] {
        var result: [Value] = []
        for selector in selectors {
            result.append(contentsOf: try selectOne(selector, from: value, root: root))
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
        root: Value
    ) throws -> [Value] {
        var result: [Value] = []
        // Visit the current value first, then its descendants in
        // document order (depth-first, members/elements in order).
        try visit(value) { v in
            result.append(contentsOf: try selectChild(selectors, from: v, root: root))
        }
        return result
    }

    /// Depth-first traversal in document order, calling `body` on every
    /// value including the root.
    private func visit(_ value: Value, _ body: (Value) throws -> Void) rethrows {
        try body(value)
        switch value {
        case .array(let elements):
            for element in elements {
                try visit(element, body)
            }
        case .object(let members):
            for (_, memberValue) in members {
                try visit(memberValue, body)
            }
        default:
            break
        }
    }

    // MARK: - Single selector

    /// Applies one selector to one value.
    private func selectOne(
        _ selector: Selector,
        from value: Value,
        root: Value
    ) throws -> [Value] {
        switch selector {
        case .name(let name):
            return selectName(name, from: value)
        case .wildcard:
            return selectWildcard(from: value)
        case .index(let index):
            return selectIndex(index, from: value)
        case .slice(let start, let end, let step):
            return selectSlice(start, end, step, from: value)
        case .filter(let expr):
            return try selectFilter(expr, from: value, root: root)
        }
    }

    // MARK: - Name

    /// A name selector selects the member of an object with that name.
    /// On a non-object it selects nothing.
    private func selectName(_ name: String, from value: Value) -> [Value] {
        guard case .object(let members) = value else { return [] }
        return members
            .filter { $0.0 == name }
            .map(\.1)
    }

    // MARK: - Wildcard

    /// A wildcard selects every element of an array, or every member
    /// value of an object. On a scalar it selects nothing.
    private func selectWildcard(from value: Value) -> [Value] {
        switch value {
        case .array(let elements):
            return elements
        case .object(let members):
            return members.map(\.1)
        default:
            return []
        }
    }

    // MARK: - Index

    /// An index selector selects the element of an array at that index.
    /// Negative indexes count from the end. Out-of-range indexes select
    /// nothing. On a non-array it selects nothing.
    private func selectIndex(_ index: Int64, from value: Value) -> [Value] {
        guard case .array(let elements) = value else { return [] }
        let length = Int64(elements.count)
        let resolved: Int64
        if index < 0 {
            resolved = length + index
        } else {
            resolved = index
        }
        guard resolved >= 0 && resolved < length else { return [] }
        return [elements[Int(resolved)]]
    }

    // MARK: - Slice

    /// A slice selector selects a range of an array using the normative
    /// algorithm of RFC 9535 section 2.3.4.2.2. On a non-array it selects
    /// nothing.
    private func selectSlice(
        _ start: Int64?,
        _ end: Int64?,
        _ step: Int64?,
        from value: Value
    ) -> [Value] {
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

        var result: [Value] = []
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
                result.append(elements[Int(i)])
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
                result.append(elements[Int(i)])
                i += resolvedStep
            }
        }
        return result
    }
}
