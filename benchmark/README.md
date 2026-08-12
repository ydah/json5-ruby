# Benchmarks

`run.rb` measures value, lexer, document, error, and strict-JSON reference
paths, including median/p95 elapsed time, allocated objects, allocations/KiB,
retained result size, MB/s, ns/byte, and documents/s. Results include a deterministic result checksum plus the
Ruby, fixture, host, CPU, compiler, YJIT, warmup, and selected environment
metadata required for same-runner comparisons.
Short-running fixtures use a declared batch count so clock resolution cannot
consume the 5% regression budget; throughput and allocations/KiB are normalized
by that count.

```sh
ruby benchmark/run.rb --iterations 25 --warmup 5 --output benchmark/results/baseline.json
ruby benchmark/compare.rb --max-regression=5 --max-allocation-regression=5 \
  benchmark/results/baseline.json benchmark/results/after.json
```

The committed baseline is a reference for the development environment, not a
portable absolute performance promise. Compare changes on the same Ruby
engine, machine, fixture checksum, and iteration settings.
`baseline.commit` identifies the code measured by the committed result.

`fixtures.yml` is the complete suite manifest. `script/generate_benchmark_fixtures`
creates its deterministic large and linearity fixtures, and
`script/check_benchmark_fixtures` rejects stale generated inputs.
The release gate uses its fixed, even process-round counts, alternates
before/after order for each pair, and requires every round plus the aggregate
to remain within both 5% thresholds.

The blocking 5% runtime/allocation gate is the manually dispatched
`benchmark-gate.yml` workflow at the pinned immutable `benchmark-builder-v*`
tag. Its base is fixed by `baseline.commit`; callers can select only the full
candidate SHA. It runs on an ephemeral labeled runner and uses the tagged
workflow revision's harness and fixtures for both implementations. Value,
lexer, document, and error modes are gated. The stdlib JSON mode is reported
only as a reference.
The gate also rejects greater-than-8x runtime growth from 1x to 4x inputs. Its
aggregate `evidence.json` must name the exact release commit before packaging.
The ordinary hosted CI
benchmark remains report-only because its hardware is not stable enough for a
release threshold.
