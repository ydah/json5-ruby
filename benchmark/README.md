# Benchmarks

`run.rb` measures a complete `JSON5.parse` call, median/p95 elapsed time, and
allocated objects. Results include a deterministic result checksum plus the
Ruby, fixture, host, CPU, compiler, YJIT, warmup, and selected environment
metadata required for same-runner comparisons.

```sh
ruby benchmark/run.rb --iterations 25 --warmup 5 --output benchmark/results/baseline.json
ruby benchmark/compare.rb --max-regression=5 --max-allocation-regression=5 \
  benchmark/results/baseline.json benchmark/results/after.json
```

The committed baseline is a reference for the development environment, not a
portable absolute performance promise. Compare changes on the same Ruby
engine, machine, fixture checksum, and iteration settings.
`baseline.commit` identifies the code measured by the committed result.
