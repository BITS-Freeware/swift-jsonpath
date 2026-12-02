# Status

- **Current milestone:** M1
- **Last done:** M1 locally green (2026-12-02): `JSONPath.Value` + strict RFC 8259 reader over `String`/`Data`; member order kept, duplicate members rejected, numbers exact (I-JSON ints as `Int64`, else `Double`), errors with line/column/byte offset; RFC 9535 equality; every suite `document` parses.
- **Next step:** push M1, check CI; then M2 (parser).
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-02: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-02: M0 skeleton: Package.swift, Query stub, conformance harness + expected-failures list, CI, check.sh. Local check green.
- 2026-12-02: M0 pushed (88fa197); CI green.
- 2026-12-02: M1: Value + strict JSON reader, unit tests for every value kind / reader error / number equality, and a test that all 475 suite documents parse. Local check green (32 tests).
