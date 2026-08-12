# Benchmarks

`run.rb` measures a complete `JSON5.parse` call, median/p95 elapsed time, and
allocated objects. Results include Ruby and fixture metadata so comparisons are
reproducible.

```sh
ruby benchmark/run.rb --iterations 5 --warmup 2 --output benchmark/results/baseline.json
ruby benchmark/compare.rb benchmark/results/baseline.json benchmark/results/after.json
```

The committed baseline is a reference for the development environment, not a
portable absolute performance promise. Compare changes on the same Ruby
engine, machine, fixture checksum, and iteration settings.
