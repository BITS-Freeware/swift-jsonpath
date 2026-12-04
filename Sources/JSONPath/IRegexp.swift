// I-Regexp (RFC 9485) support for the `match` and `search` functions.
//
// Patterns are parsed with a strict RFC 9485 grammar and run on a
// non-backtracking matcher (IRegexpParser.swift, IRegexpMatcher.swift).
// An invalid pattern yields no match (LogicalFalse), not an error, per
// RFC 9535 section 2.4.3. Compiled patterns are cached.

import Foundation

enum IRegexp {
    /// True when `pattern` is valid I-Regexp (and small enough to compile).
    static func isValid(_ pattern: String) -> Bool {
        compiled(pattern) != nil
    }

    /// Full (anchored) match: the whole string must match the pattern.
    static func fullMatch(_ string: String, pattern: String) -> Bool {
        guard let program = compiled(pattern) else { return false }
        return program.matches(Array(string.unicodeScalars), anchored: true)
    }

    /// Unanchored search: any substring may match the pattern.
    static func search(_ string: String, pattern: String) -> Bool {
        guard let program = compiled(pattern) else { return false }
        return program.matches(Array(string.unicodeScalars), anchored: false)
    }

    // MARK: Cache

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        // Keyed by UTF-8 bytes, not `String`: Swift string equality is
        // canonical equivalence, and canonically equivalent patterns such
        // as "\u{E9}" and "e\u{301}" match different scalars.
        private var entries: [[UInt8]: IRegexpProgram?] = [:]
        private let limit = 256

        func program(for pattern: String) -> IRegexpProgram? {
            let key = Array(pattern.utf8)
            lock.lock()
            if let hit = entries[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let built = IRegexpParser.parse(pattern).flatMap { IRegexpProgram.compile($0.node, sets: $0.sets) }
            lock.lock()
            if entries.count >= limit { entries.removeAll() }
            entries[key] = .some(built)
            lock.unlock()
            return built
        }
    }

    private static let cache = Cache()

    private static func compiled(_ pattern: String) -> IRegexpProgram? {
        cache.program(for: pattern)
    }
}
