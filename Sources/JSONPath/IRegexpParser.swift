// A parser for I-Regexp (RFC 9485) patterns.
//
// The parser accepts exactly the RFC 9485 grammar and nothing else, so
// features that RFC 9485 leaves out (shorthand classes like `\d`, lazy
// quantifiers, lookaround, backreferences, inline flags, `{n,}`) make a
// pattern invalid. The parser is recursive only through parenthesised
// groups, and `maxGroupDepth` bounds that recursion.
//
// One deliberate extension: `^` and `$` outside a character class are
// accepted as start-of-text and end-of-text assertions. The JSONPath
// compliance suite expects `^ab.*` and `.*bc$` to behave as anchored
// patterns (see docs/decisions/0003-iregexp-engine.md).

/// A set of Unicode scalars: ranges and general categories, optionally negated.
struct IRegexpCharSet {
    var negated = false
    var ranges: [(UInt32, UInt32)] = []
    /// General-category items; each may be complemented (`\P{..}`).
    var categories: [(Set<Unicode.GeneralCategory>, complement: Bool)] = []

    func contains(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        var hit = false
        for (lo, hi) in ranges where v >= lo && v <= hi {
            hit = true
            break
        }
        if !hit, !categories.isEmpty {
            let cat = scalar.properties.generalCategory
            for (set, complement) in categories where set.contains(cat) != complement {
                hit = true
                break
            }
        }
        return hit != negated
    }
}

indirect enum IRegexpNode {
    case empty
    case set(IRegexpCharSet)
    case startOfText
    case endOfText
    case concat([IRegexpNode])
    case alternation([IRegexpNode])
    /// `max == nil` means unbounded.
    case repeated(IRegexpNode, min: Int, max: Int?)
}

struct IRegexpParser {
    static let maxGroupDepth = 64
    /// Largest accepted repetition count in `{n}` / `{n,m}`.
    static let maxRepeat = 1000

    private let scalars: [Unicode.Scalar]
    private var pos = 0

    init(_ pattern: String) {
        scalars = Array(pattern.unicodeScalars)
    }

    /// Parses the whole pattern, or returns nil if it is not valid I-Regexp.
    static func parse(_ pattern: String) -> IRegexpNode? {
        var p = IRegexpParser(pattern)
        guard let node = p.parseAlternation(depth: 0), p.pos == p.scalars.count else {
            return nil
        }
        return node
    }

    private var peek: Unicode.Scalar? { pos < scalars.count ? scalars[pos] : nil }

    private mutating func parseAlternation(depth: Int) -> IRegexpNode? {
        guard depth <= Self.maxGroupDepth else { return nil }
        var branches: [IRegexpNode] = []
        while true {
            guard let branch = parseBranch(depth: depth) else { return nil }
            branches.append(branch)
            if peek == "|" {
                pos += 1
            } else {
                break
            }
        }
        return branches.count == 1 ? branches[0] : .alternation(branches)
    }

    private mutating func parseBranch(depth: Int) -> IRegexpNode? {
        var pieces: [IRegexpNode] = []
        while let c = peek, c != "|", c != ")" {
            guard let piece = parsePiece(depth: depth) else { return nil }
            pieces.append(piece)
        }
        switch pieces.count {
        case 0: return .empty
        case 1: return pieces[0]
        default: return .concat(pieces)
        }
    }

    private mutating func parsePiece(depth: Int) -> IRegexpNode? {
        guard let atom = parseAtom(depth: depth) else { return nil }
        guard let q = peek else { return atom }
        switch q {
        case "*":
            pos += 1
            return .repeated(atom, min: 0, max: nil)
        case "+":
            pos += 1
            return .repeated(atom, min: 1, max: nil)
        case "?":
            pos += 1
            return .repeated(atom, min: 0, max: 1)
        case "{":
            pos += 1
            guard let lo = parseNumber() else { return nil }
            var hi = lo
            if peek == "," {
                pos += 1
                guard let h = parseNumber() else { return nil }
                hi = h
            }
            guard peek == "}", lo <= hi else { return nil }
            pos += 1
            return .repeated(atom, min: lo, max: hi)
        default:
            return atom
        }
    }

    private mutating func parseNumber() -> Int? {
        var value = 0
        var digits = 0
        while let c = peek, c.value >= 0x30, c.value <= 0x39 {
            value = value * 10 + Int(c.value - 0x30)
            digits += 1
            guard digits <= 4, value <= Self.maxRepeat else { return nil }
            pos += 1
        }
        return digits > 0 ? value : nil
    }

    private mutating func parseAtom(depth: Int) -> IRegexpNode? {
        guard let c = peek else { return nil }
        pos += 1
        switch c {
        case "(":
            guard let inner = parseAlternation(depth: depth + 1), peek == ")" else {
                return nil
            }
            pos += 1
            return inner
        case "[":
            return parseClass().map { .set($0) }
        case ".":
            var set = IRegexpCharSet()
            set.negated = true
            set.ranges = [(0x0A, 0x0A), (0x0D, 0x0D)]
            return .set(set)
        case "\\":
            return parseEscape(inClass: false).map { .set($0) }
        case "^":
            return .startOfText
        case "$":
            return .endOfText
        case "*", "+", "?", "{", "}", "]", ")", "|":
            return nil
        default:
            return .set(Self.single(c.value))
        }
    }

    private static func single(_ v: UInt32) -> IRegexpCharSet {
        var s = IRegexpCharSet()
        s.ranges = [(v, v)]
        return s
    }

    /// Parses the escape after a consumed backslash.
    private mutating func parseEscape(inClass: Bool) -> IRegexpCharSet? {
        guard let e = peek else { return nil }
        pos += 1
        switch e {
        case "n": return Self.single(0x0A)
        case "r": return Self.single(0x0D)
        case "t": return Self.single(0x09)
        case "(", ")", "*", "+", "-", ".", "?", "[", "\\", "]", "^", "{", "|", "}":
            return Self.single(e.value)
        case "p", "P":
            guard peek == "{" else { return nil }
            pos += 1
            var name = ""
            while let c = peek, c != "}" {
                name.unicodeScalars.append(c)
                pos += 1
                if name.count > 2 { return nil }
            }
            guard peek == "}", let cats = Self.categories(named: name) else { return nil }
            pos += 1
            var s = IRegexpCharSet()
            s.categories = [(cats, complement: e == "P")]
            return s
        default:
            return nil
        }
    }

    /// `[` has been consumed. Grammar: `[` `^`? (`-` | CCE1) CCE1* `-`? `]`.
    private mutating func parseClass() -> IRegexpCharSet? {
        var set = IRegexpCharSet()
        if peek == "^" {
            pos += 1
            set.negated = true
        }
        var members = 0
        if peek == "-" {
            pos += 1
            members += 1
            set.ranges.append((0x2D, 0x2D))
        }
        while let c = peek {
            if c == "]" {
                // An empty class `[]` or `[^]` is not in the grammar.
                guard members > 0 else { return nil }
                pos += 1
                return set
            }
            members += 1
            if c == "-" {
                // Only allowed as the very last member, before `]`.
                pos += 1
                guard peek == "]" else { return nil }
                set.ranges.append((0x2D, 0x2D))
                continue
            }
            guard let first = parseClassMember() else { return nil }
            if peek == "-", pos + 1 < scalars.count, scalars[pos + 1] != "]" {
                // A range `a-z`; both ends must be single characters.
                pos += 1
                guard first.categories.isEmpty, first.ranges.count == 1,
                      let second = parseClassMember(),
                      second.categories.isEmpty, second.ranges.count == 1,
                      first.ranges[0].0 <= second.ranges[0].0
                else { return nil }
                set.ranges.append((first.ranges[0].0, second.ranges[0].0))
            } else {
                set.ranges.append(contentsOf: first.ranges)
                set.categories.append(contentsOf: first.categories)
            }
        }
        return nil
    }

    private mutating func parseClassMember() -> IRegexpCharSet? {
        guard let c = peek else { return nil }
        pos += 1
        switch c {
        case "\\": return parseEscape(inClass: true)
        case "[", "]", "-": return nil
        default: return Self.single(c.value)
        }
    }

    private static func categories(named name: String) -> Set<Unicode.GeneralCategory>? {
        typealias G = Unicode.GeneralCategory
        switch name {
        case "Lu": return [G.uppercaseLetter]
        case "Ll": return [G.lowercaseLetter]
        case "Lt": return [G.titlecaseLetter]
        case "Lm": return [G.modifierLetter]
        case "Lo": return [G.otherLetter]
        case "L": return [G.uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter]
        case "Mn": return [G.nonspacingMark]
        case "Mc": return [G.spacingMark]
        case "Me": return [G.enclosingMark]
        case "M": return [G.nonspacingMark, .spacingMark, .enclosingMark]
        case "Nd": return [G.decimalNumber]
        case "Nl": return [G.letterNumber]
        case "No": return [G.otherNumber]
        case "N": return [G.decimalNumber, .letterNumber, .otherNumber]
        case "Pc": return [G.connectorPunctuation]
        case "Pd": return [G.dashPunctuation]
        case "Ps": return [G.openPunctuation]
        case "Pe": return [G.closePunctuation]
        case "Pi": return [G.initialPunctuation]
        case "Pf": return [G.finalPunctuation]
        case "Po": return [G.otherPunctuation]
        case "P":
            return [G.connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
                    .initialPunctuation, .finalPunctuation, .otherPunctuation]
        case "Zs": return [G.spaceSeparator]
        case "Zl": return [G.lineSeparator]
        case "Zp": return [G.paragraphSeparator]
        case "Z": return [G.spaceSeparator, .lineSeparator, .paragraphSeparator]
        case "Sm": return [G.mathSymbol]
        case "Sc": return [G.currencySymbol]
        case "Sk": return [G.modifierSymbol]
        case "So": return [G.otherSymbol]
        case "S": return [G.mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol]
        case "Cc": return [G.control]
        case "Cf": return [G.format]
        case "Cn": return [G.unassigned]
        case "Co": return [G.privateUse]
        case "C": return [G.control, .format, .unassigned, .privateUse]
        default: return nil
        }
    }
}
