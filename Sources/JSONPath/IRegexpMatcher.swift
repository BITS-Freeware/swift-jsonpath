// A non-backtracking matcher for parsed I-Regexp patterns.
//
// The pattern is compiled to a small program and run as a Thompson/Pike
// simulation: every input character is examined once against the set of
// live states, so matching takes O(input length * program size) time
// whatever the pattern. This removes the catastrophic backtracking that
// a backtracking engine shows on patterns like `(a+)+b`.

enum IRegexpInst {
    case set(IRegexpCharSet)
    case split(Int, Int)
    case jump(Int)
    case startOfText
    case endOfText
    case match
}

struct IRegexpProgram {
    /// Largest program the compiler will build; larger patterns (e.g.
    /// deeply nested counted repetitions) are treated as unusable.
    static let maxInstructions = 10_000

    var insts: [IRegexpInst] = []

    /// Compiles `node`, or returns nil when the program would be too large.
    static func compile(_ node: IRegexpNode) -> IRegexpProgram? {
        var p = IRegexpProgram()
        guard p.emit(node) else { return nil }
        p.insts.append(.match)
        return p
    }

    private mutating func append(_ inst: IRegexpInst) -> Bool {
        guard insts.count < Self.maxInstructions else { return false }
        insts.append(inst)
        return true
    }

    private mutating func emit(_ node: IRegexpNode) -> Bool {
        switch node {
        case .empty:
            return true
        case .set(let s):
            return append(.set(s))
        case .startOfText:
            return append(.startOfText)
        case .endOfText:
            return append(.endOfText)
        case .concat(let nodes):
            for n in nodes where !emit(n) { return false }
            return true
        case .alternation(let nodes):
            var jumps: [Int] = []
            for (i, n) in nodes.enumerated() {
                if i < nodes.count - 1 {
                    let split = insts.count
                    guard append(.split(split + 1, 0)) else { return false }
                    guard emit(n) else { return false }
                    jumps.append(insts.count)
                    guard append(.jump(0)) else { return false }
                    insts[split] = .split(split + 1, insts.count)
                } else {
                    guard emit(n) else { return false }
                }
            }
            for j in jumps { insts[j] = .jump(insts.count) }
            return true
        case .repeated(let n, let min, let max):
            for _ in 0..<min where !emit(n) { return false }
            if let max {
                var splits: [Int] = []
                for _ in 0..<(max - min) {
                    splits.append(insts.count)
                    guard append(.split(insts.count + 1, 0)), emit(n) else { return false }
                }
                for s in splits { insts[s] = .split(s + 1, insts.count) }
            } else {
                let start = insts.count
                guard append(.split(start + 1, 0)), emit(n), append(.jump(start)) else {
                    return false
                }
                insts[start] = .split(start + 1, insts.count)
            }
            return true
        }
    }

    /// Runs the program over `input`. With `anchored`, the whole input
    /// must match; otherwise any substring may.
    func matches(_ input: [Unicode.Scalar], anchored: Bool) -> Bool {
        let n = input.count
        var visited = [Int](repeating: -1, count: insts.count)
        var current: [Int] = []
        var next: [Int] = []
        var stack: [Int] = []

        func add(_ list: inout [Int], _ pc: Int, at pos: Int, gen: Int) {
            stack.append(pc)
            while let top = stack.popLast() {
                if visited[top] == gen { continue }
                visited[top] = gen
                switch insts[top] {
                case .jump(let t):
                    stack.append(t)
                case .split(let a, let b):
                    stack.append(b)
                    stack.append(a)
                case .startOfText:
                    if pos == 0 { stack.append(top + 1) }
                case .endOfText:
                    if pos == n { stack.append(top + 1) }
                case .set, .match:
                    list.append(top)
                }
            }
        }

        add(&current, 0, at: 0, gen: 0)
        for i in 0...n {
            if current.isEmpty && anchored { return false }
            next.removeAll(keepingCapacity: true)
            for pc in current {
                switch insts[pc] {
                case .match:
                    if !anchored || i == n { return true }
                case .set(let s):
                    if i < n, s.contains(input[i]) {
                        add(&next, pc + 1, at: i + 1, gen: i + 1)
                    }
                default:
                    break
                }
            }
            if !anchored, i < n {
                add(&next, 0, at: i + 1, gen: i + 1)
            }
            swap(&current, &next)
        }
        return false
    }
}
