# json5-ruby

`json5-ruby` is a Pure Ruby JSON5 1.0.0 parser. Its syntactic parser is
generated from `grammar/json5.y` with Ibex 0.3.0; Ibex and ibex-runtime are
development/build dependencies only.

## Installation

```ruby
gem "json5-ruby"
```

## Usage

```ruby
require "json5"

JSON5.parse(<<~JSON5)
  {
    unquoted: 'value',
    hex: 0x2a,
    values: [true, null,],
  }
JSON5
# {"unquoted"=>"value", "hex"=>42, "values"=>[true, nil]}
```

The parser accepts comments, single-quoted strings, trailing commas,
IdentifierName keys, hexadecimal numbers, `Infinity`, and `NaN`. Input must be
a valid UTF-8 or US-ASCII Ruby `String`; other encodings are not implicitly
transcoded.

`JSON5.parse` returns Ruby values by default. Use `number_mode: :float` or
`:lexeme`, `string_mode: :code_units` for exact UTF-16 code units, and
`duplicate_keys: :first`, `:error`, or `:preserve` when the default last-value
policy is not appropriate. Lone surrogates in values require code-unit mode or
`parse_document`; `duplicate_keys: :preserve` also retains lone-surrogate
member names as `JSON5::ECMAString` keys because Ruby UTF-8 strings cannot
represent them losslessly.

```ruby
document = JSON5.parse_document("{ /* keep me */ answer: 0x2a, }")
document.root.raw
# "{ /* keep me */ answer: 0x2a, }"
```

`Document` nodes retain byte spans, raw lexemes, decoded code units, and
leading/trailing trivia. Member nodes expose trivia before `:` and around the
comma/closing separator; array nodes expose the corresponding element
separator trivia. The source is copied and frozen by default.

## Limits and diagnostics

`JSON5::Limits.default` protects input size, nesting depth, string and number
length, comment length, and container entries. Pass `limits:
JSON5::Limits.unbounded` only for trusted input. Diagnostics can be collected in
an array or sent to a callable; by default warnings are sent to `Warning.warn`.
Unescaped U+2028 and U+2029 in strings produce diagnostics.

```ruby
warnings = []
JSON5.parse("'line\u2028separator'", diagnostics: warnings)
warnings.first.code
# "unescaped_line_separator_in_string"
```

## Development

```sh
bundle install
bundle exec rake
ruby script/generate_parser
ruby script/check_generated
gem build json5.gemspec
```

The generated parser, Automaton IR, verification report, metrics, grammar,
source manifest, fixed Unicode 3.0.0 input, and conformance matrix are checked in. Runtime dependencies
are intentionally empty. See `docs/conformance-matrix.md` for the coverage
map and the design/work-plan documents under `.idea/` for the implementation
boundary and release checklist.

Security issues should be reported privately as described in [SECURITY.md](SECURITY.md).
Conformance scope and known limitations are recorded in
[docs/conformance-report.md](docs/conformance-report.md).

## Compatibility

The public API is `JSON5`; `Json5` remains an alias for the initial gem
scaffold. The supported Ruby version is 3.2 or newer. This project does not
execute input as Ruby code and never converts member names to symbols.

## License

MIT. See [LICENSE.txt](LICENSE.txt).
