# Performance baseline

The implementation is byte-oriented and keeps the common ASCII lexer path
linear. The benchmark runner measures value, lexer, document, and error paths,
including median/p95 time, throughput, allocations/KiB, and retained result
size without adding a runtime dependency. Strict `JSON.parse` is recorded only
as a reference.

Run:

```sh
ruby benchmark/run.rb --iterations 25 --warmup 5 --output benchmark/results.json
```

Results are environment-specific. Compare results only on the same Ruby
engine, machine, fixture, and iteration settings.

The committed reference is [benchmark/results/baseline.json](../benchmark/results/baseline.json)
at the commit recorded in `benchmark/baseline.commit`. There is no fixed
cross-machine latency threshold; release review uses `benchmark/compare.rb`
and records any regression with the matching environment metadata. The manually
dispatched default-branch benchmark workflow enforces the 5% runtime and
allocation thresholds on its ephemeral stable-runner pool; hosted CI is
report-only. The gate uses the complete `benchmark/fixtures.yml` manifest and
also rejects greater-than-8x growth from 1x to 4x whitespace, comment, escape,
identifier, decimal, and malformed-suffix inputs. Its base revision is fixed by
`benchmark/baseline.commit`; a dispatch caller can choose only the candidate.
