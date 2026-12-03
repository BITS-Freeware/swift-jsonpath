// I-Regexp (RFC 9485) to NSRegularExpression translation.
//
// I-Regexp is a restricted regular-expression grammar. The one semantic
// difference from NSRegularExpression (ICU) that matters here is that
// `.` matches any character except CR and LF. We translate by rewriting
// `.` outside a character class to `[^\r\n]` and passing everything else
// through. An invalid pattern yields no match (LogicalFalse), not an
// error, per RFC 9535 2.4.3.

import Foundation

enum IRegexp {
    /// True when `pattern` is a syntactically valid I-Regexp.
    ///
    /// Checks escape validity and character-class balance. Parenthesis
    /// balance is left to NSRegularExpression, which rejects unbalanced
    /// groups.
    static func isValid(_ pattern: String) -> Bool {
        var inClass = false
        var i = pattern.startIndex
        while i < pattern.endIndex {
            let c = pattern[i]
            if c == "\\" {
                let next = pattern.index(after: i)
                guard next < pattern.endIndex else { return false }
                let e = pattern[next]
                if e == "p" || e == "P" {
                    // \p{...} / \P{...}: must be followed by a closed brace.
                    let after = pattern.index(after: next)
                    guard after < pattern.endIndex, pattern[after] == "{" else {
                        return false
                    }
                    var j = pattern.index(after: after)
                    var closed = false
                    while j < pattern.endIndex {
                        if pattern[j] == "}" { closed = true; break }
                        j = pattern.index(after: j)
                    }
                    guard closed else { return false }
                    i = pattern.index(after: j)
                    continue
                }
                i = pattern.index(after: next)
                continue
            }
            if c == "[" {
                if inClass { return false }
                inClass = true
            } else if c == "]" {
                if !inClass { return false }
                inClass = false
            }
            i = pattern.index(after: i)
        }
        return !inClass
    }

    /// Translate an I-Regexp pattern to an NSRegularExpression pattern.
    /// `.` outside a character class becomes `[^\r\n]`; everything else
    /// (escapes, classes, quantifiers, anchors) passes through.
    static func translate(_ pattern: String) -> String {
        var out = ""
        var inClass = false
        var i = pattern.startIndex
        while i < pattern.endIndex {
            let c = pattern[i]
            if c == "\\" {
                let next = pattern.index(after: i)
                guard next < pattern.endIndex else {
                    out.append(c)
                    break
                }
                let e = pattern[next]
                if e == "p" || e == "P" {
                    let after = pattern.index(after: next)
                    if after < pattern.endIndex, pattern[after] == "{" {
                        var j = pattern.index(after: after)
                        out.append("\\")
                        out.append(e)
                        out.append("{")
                        while j < pattern.endIndex, pattern[j] != "}" {
                            out.append(pattern[j])
                            j = pattern.index(after: j)
                        }
                        if j < pattern.endIndex {
                            out.append("}")
                            i = pattern.index(after: j)
                            continue
                        }
                    }
                    out.append(c)
                    out.append(e)
                    i = pattern.index(after: next)
                    continue
                }
                out.append(c)
                out.append(e)
                i = pattern.index(after: next)
                continue
            }
            if c == "[" {
                inClass = true
                out.append(c)
            } else if c == "]" {
                inClass = false
                out.append(c)
            } else if c == ".", !inClass {
                out.append("[^\\r\\n]")
            } else {
                out.append(c)
            }
            i = pattern.index(after: i)
        }
        return out
    }

    /// Full (anchored) match: the whole string must match the pattern.
    ///
    /// Uses ICU's absolute anchors `\A` and `\z` rather than `^`/`$`,
    /// because `$` also matches before a trailing newline and would let
    /// `match("ab\n", "ab")` succeed.
    static func fullMatch(_ string: String, pattern: String) -> Bool {
        guard isValid(pattern) else { return false }
        let translated = "\\A(?:" + translate(pattern) + ")\\z"
        guard let re = try? NSRegularExpression(pattern: translated) else {
            return false
        }
        let range = NSRange(string.startIndex..., in: string)
        return re.firstMatch(in: string, range: range) != nil
    }

    /// Unanchored search: any substring may match the pattern.
    static func search(_ string: String, pattern: String) -> Bool {
        guard isValid(pattern) else { return false }
        let translated = translate(pattern)
        guard let re = try? NSRegularExpression(pattern: translated) else {
            return false
        }
        let range = NSRange(string.startIndex..., in: string)
        return re.firstMatch(in: string, range: range) != nil
    }
}
