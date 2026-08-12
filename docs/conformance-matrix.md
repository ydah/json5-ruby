# JSON5 1.0.0 conformance matrix

The matrix tracks the behavior required by the JSON5 1.0.0 specification and the
ECMAScript 5.1 lexical rules used by it.

Fixture IDs are stable evidence identifiers. Their source files, typed expected
results, and provenance are recorded in `spec/fixtures/conformance/cases.yml`.

| ID | Spec section | Requirement | Positive tests | Negative tests | Implementation | Status |
|---|---|---|---|---|---|---|
| TEXT-001 | JSON5Text | empty input is invalid because one value is required | - | `TEXT-EMPTY-001` | `grammar/json5.y` | covered |
| TEXT-002 | JSON5Text | trailing whitespace and comments are accepted | `TEXT-TRIVIA-001` | - | `lib/json5/lexer.rb` | covered |
| TEXT-003 | JSON5Text | a second top-level value is rejected | - | `TEXT-TRAILING-001` | `lib/json5/parser.rb` | covered |
| TEXT-004 | JSON5Text | punctuation suffix tokens after a value are rejected | - | `TEXT-SUFFIX-001` | `lib/json5/parser.rb` | covered |
| VALUE-001 | JSON5Value | object, array, string, number, Boolean, and null are top-level values | `TEXT-TOPLEVEL-001`<br>`VALUE-STRING-001`<br>`VALUE-BOOLEAN-001`<br>`VALUE-NULL-001`<br>`VALUE-TOPLEVEL-001` | - | `grammar/json5.y` | covered |
| OBJ-001 | JSON5Object / JSON5Array | empty containers are accepted | `OBJ-EMPTY-001` | - | `grammar/json5.y` | covered |
| OBJ-002 | JSON5Member / JSON5ElementList | one member or element is accepted | `OBJ-SINGLE-001` | - | `grammar/json5.y` | covered |
| OBJ-003 | JSON5MemberList / JSON5ElementList | multiple members or elements are accepted | `OBJ-MULTIPLE-001` | - | `grammar/json5.y` | covered |
| OBJ-004 | JSON5Object / JSON5Array | one trailing comma is accepted | `OBJECT-GRAMMAR-001`<br>`ARRAY-TRAILING-001` | - | `grammar/json5.y` | covered |
| OBJ-005 | JSON5Object / JSON5Array | a second trailing comma is rejected | - | `OBJECT-DOUBLE-COMMA-001`<br>`ARR-DOUBLE-COMMA-001` | `grammar/json5.y` | covered |
| ARR-001 | JSON5Array | array holes are rejected | - | `ARRAY-HOLE-001` | `grammar/json5.y` | covered |
| OBJ-006 | JSON5MemberName | quoted and unquoted member names are accepted | `OBJ-NAMES-001` | - | `grammar/json5.y` | covered |
| OBJ-007 | JSON5MemberName | literal keyword spellings are accepted as member names | `OBJECT-KEYWORDS-001` | - | `grammar/json5.y` | covered |
| DUP-001 | API duplicate policy | last, first, error, and preserve policies are fixed | `OBJECT-DUPLICATE-001`<br>`DUP-POLICIES-001` | - | `lib/json5/ruby_value_builder.rb` | covered |
| WS-001 | Whitespace | U+0009, U+000A, U+000B, U+000C, U+000D, and U+0020 are accepted | `WS-ASCII-001` | - | `lib/json5/lexer.rb` | covered |
| WS-002 | Whitespace | U+00A0, U+2028, U+2029, and U+FEFF are accepted | `WS-UNICODE-001` | - | `lib/json5/lexer.rb` | covered |
| WS-003 | Whitespace | every pinned Unicode 3.0 Zs character is accepted | `NUMBER-WHITESPACE-001`<br>`WS-ALL-ZS-001` | - | `lib/json5/unicode_tables.rb` | covered |
| COMMENT-001 | SingleLineComment | line comments terminate at LF, CRLF, CR, LS, PS, or EOF | `COMMENT-EOL-001` | - | `lib/json5/lexer.rb` | covered |
| COMMENT-002 | MultiLineComment | a closed block comment is trivia | `COMMENT-SIMPLE-001` | - | `lib/json5/lexer.rb` | covered |
| COMMENT-003 | MultiLineComment | nested-looking text closes at the first closing delimiter | `COMMENT-BLOCK-001` | - | `lib/json5/lexer.rb` | covered |
| COMMENT-004 | MultiLineComment | an unclosed block comment is rejected | - | `COMMENT-UNCLOSED-001` | `lib/json5/lexer.rb` | covered |
| COMMENT-005 | Comments | a slash that does not start a comment is rejected | - | `COMMENT-SLASH-001` | `lib/json5/lexer.rb` | covered |
| COMMENT-006 | Lexical token boundaries | comments inside identifiers and numbers are rejected | - | `COMMENT-TOKEN-BOUNDARY-001` | `lib/json5/lexer.rb` | covered |
| IDENT-001 | IdentifierStart | ASCII letters, dollar signs, and underscores are accepted | `IDENT-ASCII-001` | - | `lib/json5/lexer.rb` | covered |
| IDENT-002 | IdentifierPart | decimal digits are accepted only after the start | `IDENT-DIGIT-001` | - | `lib/json5/unicode_tables.rb` | covered |
| IDENT-003 | IdentifierPart | combining marks are accepted only after the start | `IDENT-COMBINING-001` | - | `lib/json5/unicode_tables.rb` | covered |
| IDENT-004 | IdentifierPart | ZWNJ and ZWJ are accepted only after the start | `IDENT-ZWNJ-ZWJ-001` | - | `lib/json5/unicode_tables.rb` | covered |
| IDENT-005 | UnicodeEscapeSequence | four-digit Unicode escapes are accepted by position | `IDENT-UNICODE-ESCAPE-001` | - | `lib/json5/lexer.rb` | covered |
| IDENT-006 | UnicodeEscapeSequence | invalid hex count and alternate escape forms are rejected | - | `IDENT-ESCAPE-LENGTH-001` | `lib/json5/lexer.rb` | covered |
| IDENT-007 | IdentifierName | decoded escape code units are revalidated as start or part | - | `IDENT-ESCAPE-BOUNDARY-001` | `lib/json5/unicode_tables.rb` | covered |
| IDENT-008 | IdentifierName / JSON5Value | escaped keywords are member names but not literal values | `IDENT-ESCAPED-KEYWORD-001` | `IDENT-ESCAPED-KEYWORD-002` | `lib/json5/lexer.rb` | covered |
| IDENT-009 | IdentifierName / JSON5Value | truex and Infinityx are identifiers by maximal munch | - | `IDENT-KEYWORD-SUFFIX-001`<br>`IDENT-KEYWORD-SUFFIX-COMPLETE-001` | `lib/json5/lexer.rb` | covered |
| IDENT-010 | JSON5MemberName | arbitrary strings are accepted as quoted keys | `IDENT-QUOTED-KEY-001` | - | `grammar/json5.y` | covered |
| IDENT-011 | IdentifierName | pinned Unicode letters are accepted as member names | `IDENT-UNICODE-001` | - | `lib/json5/unicode_tables.rb` | covered |
| STRING-001 | StringLiteral | single- and double-quoted strings are accepted | `STRING-QUOTES-001`<br>`STRING-QUOTE-PAIR-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-002 | StringLiteral | mismatched delimiters are rejected | - | `STRING-MISMATCH-001` | `lib/json5/lexer.rb` | covered |
| STRING-003 | EscapeSequence | every named escape decodes to its specified code unit | `STRING-NAMED-ESCAPES-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-004 | EscapeSequence | null escape is accepted and a following decimal digit is rejected | `STRING-ESCAPE-001` | `STRING-NULL-DIGIT-001` | `lib/json5/lexer.rb` | covered |
| STRING-005 | HexEscapeSequence | exactly two hexadecimal digits are required | `STRING-HEX-ESCAPE-001` | `STRING-ESCAPE-MALFORMED-001` | `lib/json5/lexer.rb` | covered |
| STRING-006 | UnicodeEscapeSequence | exactly four hexadecimal digits decode one UTF-16 code unit | `STRING-UNICODE-ESCAPE-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-007 | NonEscapeCharacter | non-special escape characters and escaped slash are accepted | `STRING-NONESCAPE-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-008 | EscapeSequence | decimal escapes one through nine are rejected | - | `STRING-DECIMAL-ESCAPE-001` | `lib/json5/lexer.rb` | covered |
| STRING-009 | LineContinuation | LF, CR, CRLF, LS, and PS continuations are accepted | `STRING-CONTINUATION-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-010 | StringLiteral | unescaped LF and CR line terminators are rejected | - | `STRING-RAW-LINE-001` | `lib/json5/lexer.rb` | covered |
| STRING-011 | StringLiteral / diagnostics | unescaped U+2028 and U+2029 are accepted with warnings | `STRING-LS-001`<br>`STRING-PS-001` | - | `lib/json5/diagnostic.rb` | covered |
| STRING-012 | UTF-16 conversion | lone surrogates are preserved in code-unit mode and valid pairs combine | `STRING-LONE-SURROGATE-001`<br>`STRING-SURROGATE-PAIR-001` | `STRING-LONE-SURROGATE-002` | `lib/json5/ecma_string.rb` | covered |
| STRING-013 | StringLiteral | unescaped NUL and non-line control characters are preserved | `STRING-CONTROL-001` | - | `lib/json5/lexer.rb` | covered |
| STRING-014 | StringLiteral | unterminated quotes and terminal backslashes are rejected | - | `STRING-UNTERMINATED-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-001 | DecimalIntegerLiteral | zero and non-zero integers are accepted | `NUMBER-INTEGER-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-002 | DecimalIntegerLiteral | decimal integers with a leading zero are rejected | - | `NUMBER-LEADING-ZERO-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-003 | DecimalLiteral | 1.0, .1, 1., and 1.e2 shapes are accepted | `NUMBER-DECIMAL-001`<br>`NUMBER-DECIMAL-SHAPES-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-004 | ExponentPart | lower/upper E and absent/plus/minus exponent signs are accepted | `NUMBER-EXPONENT-CASE-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-005 | ExponentPart | an exponent without decimal digits is rejected | - | `NUMBER-EXPONENT-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-006 | HexIntegerLiteral | lower- and upper-case hexadecimal prefixes are accepted | `NUMBER-HEX-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-007 | HexIntegerLiteral | a hexadecimal prefix without valid digits is rejected | - | `NUMBER-MALFORMED-HEX-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-008 | NumericLiteral | explicit plus and minus are accepted on finite number forms | `NUMBER-FINITE-SIGNS-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-009 | NumericLiteral | Infinity and NaN accept absent, plus, and minus signs atomically | `NUMBER-INFINITY-001`<br>`NUMBER-NAN-001`<br>`NUMBER-SIGNED-001`<br>`NUMBER-SPECIAL-SIGNS-COMPLETE-001` | - | `lib/json5/lexer.rb` | covered |
| NUMBER-010 | NumericLiteral | case-mismatched Infinity and NaN spellings are rejected | - | `NUMBER-SPECIAL-CASE-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-011 | NumericLiteral | invalid identifier suffixes cannot follow numeric or special values | - | `NUMBER-TOKEN-BOUNDARY-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-012 | NumericLiteral | whitespace or comments cannot separate a sign from its body | - | `NUMBER-COMMENT-SIGN-001`<br>`NUMBER-SIGN-TRIVIA-001` | `lib/json5/lexer.rb` | covered |
| NUMBER-013 | Numeric conversion | minus-zero sign and binary64 bit pattern are preserved | `NUMBER-NEGATIVE-ZERO-001`<br>`NUMBER-FLOAT-BITS-001` | - | `lib/json5/number_value.rb` | covered |
| NUMBER-014 | Numeric conversion / binary64 | rounding, overflow, and underflow follow fixed binary64 oracles | `NUMBER-HEX-ROUNDING-001`<br>`NUMBER-BINARY64-BOUNDARY-001` | - | `lib/json5/number_value.rb` | covered |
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
