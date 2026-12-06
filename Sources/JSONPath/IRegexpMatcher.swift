// A non-backtracking matcher for parsed I-Regexp patterns.
//
// The pattern is compiled to a small program and run as a Thompson/Pike
// simulation: every input character is examined once against the set of
// live states, so matching takes O(input length * program size) time
// whatever the pattern. This removes the catastrophic backtracking that
// a backtracking engine shows on patterns like `(a+)+b`.

enum IRegexpInst {
    /// Consume one scalar that is in `sets[id]`.
    case set(Int)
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
    /// Largest number of compile steps; a backstop for nodes that emit no
    /// instructions and so never reach `maxInstructions`.
    static let maxCompileSteps = 1_000_000

    private var compileSteps = 0
    var insts: [IRegexpInst] = []
    var sets: [IRegexpCharSet] = []

    /// Compiles `node`, or returns nil when the program would be too large.
    static func compile(_ node: IRegexpNode, sets: [IRegexpCharSet]) -> IRegexpProgram? {
        var p = IRegexpProgram()
        p.sets = sets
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
        compileSteps += 1
        guard compileSteps <= Self.maxCompileSteps else { return false }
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
            for _ in 0..<min {
                let before = insts.count
                guard emit(n) else { return false }
                // A node that emits nothing (such as `()`) matches only the
                // empty string, so repeating it changes nothing.
                if insts.count == before { return true }
            }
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
        var state = State(instCount: insts.count, setCount: sets.count)
        var current: [Int] = []
        var next: [Int] = []
        current.reserveCapacity(insts.count)
        next.reserveCapacity(insts.count)

        addThread(&current, 0, at: 0, n: n, &state)
        for i in 0...n {
            if current.isEmpty && anchored { return false }
            next.removeAll(keepingCapacity: true)
            for pc in current {
                switch insts[pc] {
                case .match:
                    if !anchored || i == n { return true }
                case .set(let id):
                    guard i < n else { break }
                    // Each set is tested at most once per position.
                    if state.memoPos[id] != i {
                        state.memoPos[id] = i
                        state.memoHit[id] = sets[id].contains(input[i])
                    }
                    if state.memoHit[id] {
                        addThread(&next, pc + 1, at: i + 1, n: n, &state)
                    }
                default:
                    break
                }
            }
            if !anchored, i < n {
                addThread(&next, 0, at: i + 1, n: n, &state)
            }
            swap(&current, &next)
        }
        return false
    }

    /// Scratch space for one run of `matches`.
    private struct State {
        /// The position at which each instruction was last added.
        var visited: [Int]
        var stack: [Int] = []
        /// Per set: the position last tested and the answer there.
        var memoPos: [Int]
        var memoHit: [Bool]

        init(instCount: Int, setCount: Int) {
            visited = [Int](repeating: -1, count: instCount)
            memoPos = [Int](repeating: -1, count: setCount)
            memoHit = [Bool](repeating: false, count: setCount)
        }
    }

    /// Adds the thread at `pc` and everything reachable from it without
    /// consuming input to `list`, for input position `pos`.
    private func addThread(_ list: inout [Int], _ pc: Int, at pos: Int, n: Int, _ state: inout State) {
        state.stack.append(pc)
        while let top = state.stack.popLast() {
            if state.visited[top] == pos { continue }
            state.visited[top] = pos
            switch insts[top] {
            case .jump(let t):
                state.stack.append(t)
            case .split(let a, let b):
                state.stack.append(b)
                state.stack.append(a)
            case .startOfText:
                if pos == 0 { state.stack.append(top + 1) }
            case .endOfText:
                if pos == n { state.stack.append(top + 1) }
            case .set, .match:
                list.append(top)
            }
        }
    }
}
