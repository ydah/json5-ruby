# Performance baseline

The implementation is byte-oriented and keeps the common ASCII lexer path
linear. The benchmark runner measures end-to-end parse time, throughput, and
allocated objects without adding a runtime dependency.

Run:

```sh
ruby benchmark/run.rb --iterations 5 --output benchmark/results.json
```

Results are environment-specific. Compare results only on the same Ruby
engine, machine, fixture, and iteration settings.
