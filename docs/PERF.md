# Performance

Benchmark of the evaluator over a single document. The numbers here are
reference points for regressions, not targets: they depend on the
machine and the Swift toolchain, so compare a run against the previous
run on the same machine, not against the absolute value.

## Method

- **Document.** A single JSON object of roughly 1 MiB, generated
  deterministically (fixed seed `0x5EED`) so every run uses the same
  input. It holds a `catalog.items` array of ~8,300 objects, each with
  the members `id`, `name`, `price`, `stock`, `tag`, `score`, `active`
  and `region`. The serialized size is reported by the run.
- **Queries.** Ten typical queries, one of which is a descendant query
  (`$..region`) and one of which is a filter using the `match` function
  (I-Regexp, RFC 9485).
- **Iterations.** Each query is evaluated 10,000 times. The first
  evaluation is a warm-up and is not timed.
- **Build.** Release configuration (`swift build -c release`).
- **Run.** `swift run -c release Benchmark`, which is what
  `scripts/check.sh` (full mode) and CI run.

## Results

Recorded 2026-12-03 on the development Mac (Apple silicon, Xcode Swift
toolchain).

| Query | Time (ms) | Results |
|---|---:|---:|
| `$` | 0.4 | 1 |
| `$.catalog` | 2.1 | 1 |
| `$.catalog.meta.count` | 5.8 | 1 |
| `$.catalog.items[0].name` | 6.9 | 1 |
| `$.catalog.items[0:5]` | 9.3 | 5 |
| `$.catalog.items[*].id` | 18357.1 | 8334 |
| `$..region` | 58670.2 | 8334 |
| `$.catalog.items[?(@.stock > 400)]` | 24704.0 | 1616 |
| `$.catalog.items[?match(@.tag, 'a.*')]` | 173004.0 | 2086 |
| `$.catalog.items[?(@.active && @.score > 50)]` | 44569.9 | 4083 |

## Notes

- Direct member and index lookups are sub-millisecond.
- Queries that must visit every array element (wildcard, descendant,
  filter) scale with the array size; the descendant query is the most
  expensive of the plain navigations because it walks the whole tree.
- The `match` filter is the slowest query by a wide margin: each
  candidate is tested with an I-Regexp match, which is far more work
  than a numeric or boolean comparison. This is expected and is the
  cost of the function extension, not a defect.

## Since 0.1.0

On 2026-12-23 the evaluator was changed to pass on nodes one at a time, with
paths as links to the parent and without paths inside filters. On one Linux
machine (compare these with each other only), for a document of 6.7 MB with
100,000 objects:

| | before (ms) | after (ms) |
|---|---:|---:|
| Read the document | 278 | 78 |
| `$..id` | 110 | 56 |
| `$[?@.score > 1000 && @.id < 90000]` | 118 | 48 |
| `$[?match(@.name, 'user.*9')]` | 176 | 140 |
