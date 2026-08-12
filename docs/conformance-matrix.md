# JSON5 1.0.0 conformance matrix

The matrix tracks the behavior required by the JSON5 1.0.0 specification and the
ECMAScript 5.1 lexical rules used by it.

Fixture IDs are stable evidence identifiers. Their source files, typed expected
results, and provenance are recorded in `spec/fixtures/conformance/cases.yml`.

| ID | Spec section | Requirement | Positive tests | Negative tests | Implementation | Status |
|---|---|---|---|---|---|---|
| TEXT-001 | JSON5Text | one top-level value is required | `TEXT-TOPLEVEL-001` | `TEXT-EMPTY-001` | `grammar/json5.y` | covered |
| TEXT-002 | JSON5Text | trailing tokens are rejected | - | `TEXT-TRAILING-001` | `lib/json5/parser.rb` | covered |
| VALUE-001 | JSON5Value | top-level scalar values are accepted | `VALUE-STRING-001`<br>`VALUE-BOOLEAN-001`<br>`VALUE-NULL-001` | - | `grammar/json5.y` | covered |
| WS-001 | Whitespace | JSON5 whitespace and BOM are accepted | `WS-UNICODE-001` | - | `lib/json5/lexer.rb` | covered |
| WS-002 | Whitespace / Number | Unicode whitespace is accepted after numeric tokens | `NUMBER-WHITESPACE-001` | - | `lib/json5/lexer.rb` | covered |
| COMMENT-001 | Comments | line comments terminate at LF, CRLF, CR, LS, PS, or EOF; block comments are trivia | `COMMENT-EOL-001`<br>`COMMENT-BLOCK-001` | - | `lib/json5/lexer.rb` | covered |
| COMMENT-002 | Comments | unterminated block comments fail | - | `COMMENT-UNCLOSED-001` | `lib/json5/lexer.rb` | covered |
| IDENT-001 | IdentifierName | IdentifierName and literal spellings are member names | `OBJECT-KEYWORDS-001`<br>`IDENT-UNICODE-001` | - | `lib/json5/lexer.rb` | covered |
| IDENT-002 | IdentifierName | escaped identifiers validate start/part classes and remain identifiers | `IDENT-ESCAPED-KEYWORD-001` | `IDENT-ESCAPED-KEYWORD-002` | `lib/json5/unicode_tables.rb` | covered |
| IDENT-003 | IdentifierName | maximal munch rejects keyword-suffixed top-level identifiers | - | `IDENT-KEYWORD-SUFFIX-001` | `lib/json5/lexer.rb` | covered |
| STRING-001 | StringLiteral | single and double quoted strings | `STRING-QUOTES-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-002 | EscapeSequence | escapes and line continuation | `STRING-ESCAPE-001` | `STRING-ESCAPE-MALFORMED-001` | `lib/json5/lexer.rb` | covered |
| STRING-003 | StringLiteral | U+2028/U+2029 diagnostics | `STRING-LS-001`<br>`STRING-PS-001` | - | `lib/json5/diagnostic.rb` | covered |
| STRING-004 | StringLiteral / conversion | UTF-16 code units preserve lone surrogates and Ruby strings reject them by default | `STRING-LONE-SURROGATE-001` | `STRING-LONE-SURROGATE-002` | `lib/json5/ecma_string.rb` | covered |
| NUMBER-001 | NumericLiteral | decimal, hexadecimal and special numbers | `NUMBER-DECIMAL-001`<br>`NUMBER-HEX-001`<br>`NUMBER-INFINITY-001`<br>`NUMBER-NAN-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-002 | NumericLiteral | malformed numbers and leading zeroes fail | - | `NUMBER-LEADING-ZERO-001`<br>`NUMBER-EXPONENT-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-003 | NumericLiteral | signs are atomic with numeric bodies and special numbers | `NUMBER-SIGNED-001` | `NUMBER-COMMENT-SIGN-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-004 | NumericLiteral / binary64 | negative zero bit patterns and hexadecimal conversion semantics are preserved | `NUMBER-NEGATIVE-ZERO-001`<br>`NUMBER-FLOAT-BITS-001`<br>`NUMBER-HEX-ROUNDING-001` | - | `lib/json5/number_value.rb` | covered |
| OBJECT-001 | JSON5Member / JSON5Object | objects, keys, duplicate policies, and one trailing comma | `OBJECT-DUPLICATE-001`<br>`OBJECT-GRAMMAR-001` | `OBJECT-DOUBLE-COMMA-001` | `grammar/json5.y` | covered |
| ARRAY-001 | JSON5Array | arrays and one trailing comma; holes are rejected | `ARRAY-TRAILING-001` | `ARRAY-HOLE-001` | `grammar/json5.y` | covered |
| DUP-001 | API duplicate policy | duplicate key policies | `DUP-POLICIES-001` | - | `lib/json5/ruby_value_builder.rb` | covered |
| ENC-001 | Input encoding | invalid UTF-8 is rejected | - | `ENC-INVALID-001` | `lib/json5/input.rb` | covered |
| UNICODE-001 | ECMAScript 5.1 IdentifierName | pinned Unicode 3.0.0 predicates match every BMP code point | `UNICODE-BMP-001` | - | `lib/json5/unicode_tables.rb` | covered |
| LIMIT-001 | API limits | configured limits fail early | - | `LIMIT-BOUNDARY-001` | `lib/json5/limits.rb` | covered |
| INPUT-001 | API load | load enforces limits even when a reader ignores chunk size | - | `INPUT-LIMIT-001` | `lib/json5/parser.rb` | covered |
| API-001 | API option validation | load and Document reject invalid or unsupported options | - | `API-OPTIONS-001` | `lib/json5/parser.rb` | covered |
| ERROR-001 | Error model | parser and builder errors expose source context | - | `ERROR-CONTEXT-001` | `lib/json5/errors.rb` | covered |
| ERROR-002 | Error model | EOF diagnostics never extend beyond the source | - | `ERROR-EOF-001` | `lib/json5/lexer.rb` | covered |
| PERF-001 | Resource safety | literal token context is released after reduction | - | `PERF-TOKEN-RETENTION-001` | `lib/json5/ruby_value_builder.rb` | covered |
| DOC-001 | Document mode | lossless document spans and trivia | `DOC-LOSSLESS-001` | - | `lib/json5/document_parser.rb` | covered |
| DIFF-001 | Strict JSON subset | values agree with the standard-library JSON parser | `JSON-DIFFERENTIAL-001` | - | `lib/json5/parser.rb` | covered |

## Fuzz regressions

The deterministic generator configuration and invalid-mutation registry live in
`spec/fixtures/conformance/fuzz.yml`. When a seed finds a failure, follow the
minimization and stable-fixture procedure in `spec/fixtures/conformance/README.md`;
the generated source is never accepted or rejected solely because another JSON5
implementation behaves the same way.
