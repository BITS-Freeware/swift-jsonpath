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
  expensive. Compiled programs are cached (256 entries).
- Characters are Unicode scalars; `\p{..}` uses the Swift standard
  library's general categories.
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
