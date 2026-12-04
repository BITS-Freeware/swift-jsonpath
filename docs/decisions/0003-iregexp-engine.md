# 0003: Own I-Regexp parser and non-backtracking matcher

## Context

`match` and `search` used to check a pattern loosely and hand it to
`NSRegularExpression` (ICU, backtracking). That accepted constructs that
RFC 9485 forbids (`\d`, lookahead, backreferences, lazy quantifiers,
inline flags), so results differed from other implementations, and it
allowed catastrophic backtracking (`(a+)+$` on 40 characters never
finished). Patterns were also recompiled on every evaluation.

## Decision

- Parse patterns with a strict RFC 9485 grammar (`IRegexpParser.swift`).
  Anything outside the grammar is invalid, and an invalid pattern gives
  false (RFC 9535 section 2.4.3).
- Match with a Thompson/Pike simulation (`IRegexpMatcher.swift`): time is
  O(input length x program size), with no backtracking. The program is
  capped at 10,000 instructions, group nesting at 64 and counted
  repetitions at 1,000, so hostile patterns are rejected rather than
  expensive. Character classes are sorted and merged at parse time and
  tested once per input position, so their size does not multiply the
  cost. Compiled programs are cached (256 entries), keyed by the
  pattern's exact scalars.
- The worst case left is a program near the cap over a long string:
  about 4 s for `(a{1000}){9}b` against 100,000 characters in a release
  build. A lower cap or a lazy DFA would reduce it.
- Characters are Unicode scalars; `\p{..}` uses the Swift standard
  library's general categories (RFC 9485 allows categories only, no
  blocks). `.` is `[^\n\r]`.
- `{n,}` is accepted (RFC 9485 `quantity = QuantExact [ "," [ QuantExact ] ]`).
  Two forms the ABNF alone would allow are rejected: `{n,m}` with n > m
  (an error in ICU and other engines), and `[^]`, which the ABNF can read
  as a class holding `^` but which the parser, like common dialects,
  reads as an empty negated class.
- `^` and `$` outside a character class are accepted as start-of-text and
  end-of-text assertions. RFC 9485's grammar strictly makes them ordinary
  characters, but the vendored compliance suite ("explicit caret",
  "explicit dollar") expects them to anchor, and the suite is not edited.

## Consequences

- No dependence on ICU/NSRegularExpression for patterns; same behaviour on
  every platform.
- Patterns using features outside I-Regexp that used to match now do not.
- The `^`/`$` choice deviates from a literal reading of RFC 9485 and needs
  a maintainer decision (listed in STATUS.md).
