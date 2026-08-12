# Compatibility notes

- JSON5 1.0.0 syntax is the strict default.
- Input is UTF-8 or US-ASCII only.
- Non-BMP literal IdentifierName characters are rejected by the strict
  ECMAScript 5.1 baseline; escaped UTF-16 code units are validated by position.
- Ruby value mode rejects lone surrogates by default. `string_mode:
  :code_units` and `parse_document` retain them; `duplicate_keys: :preserve`
  retains lone-surrogate member names as `ECMAString` keys.
- Duplicate members default to the last value; `:first`, `:error`, and
  `:preserve` are available.
- `NumberValue` keeps the original lexeme in `number_mode: :lexeme`.
- Error compatibility is provided by `JSON5::Error#code` and its structured
  location fields rather than by message wording.
