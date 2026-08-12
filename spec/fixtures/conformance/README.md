# Conformance fixtures

`cases.yml` is the safe, typed manifest for the specification-derived `.json5`
sources. Every case has a stable ID, a source section, a pinned standard version,
and either a whitelisted assertion type or an expected `JSON5::Error` subclass.
The runner uses `YAML.safe_load` with aliases disabled and never evaluates fixture
metadata as Ruby code.

## Turning a fuzz failure into a regression fixture

1. Re-run `bundle exec rspec spec/fuzz_spec.rb` with the reported seed and source.
2. Minimize the source while preserving the same parser behavior.
3. Classify it against the JSON5 1.0.0 or ECMAScript 5.1 source section; do not use
   another implementation as the sole oracle.
4. Add the minimized `.json5` source with a new stable ID and add typed metadata to
   `cases.yml`, including provenance and the expected value or error boundary.
5. Reference the ID in `docs/conformance-matrix.md`, run the focused conformance
   spec, and regenerate `docs/conformance-report.md`.

Seeds and generator controls live in `fuzz.yml`. A changed seed or iteration count
is an intentional conformance-evidence change and must update the generated report.
