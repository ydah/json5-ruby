# JSON5 1.0.0 conformance matrix

The matrix tracks the behavior required by the JSON5 1.0.0 specification and the
ECMAScript 5.1 lexical rules used by it.

| ID | Spec section | Requirement | Positive tests | Negative tests | Implementation | Status |
|---|---|---|---|---|---|---|
| TEXT-001 | JSON5Text | one top-level value is required | parser specs | parser specs | `grammar/json5.y` | covered |
| TEXT-002 | JSON5Text | trailing tokens are rejected | - | parser specs | `lib/json5/parser.rb` | covered |
| WS-001 | Whitespace | JSON5 whitespace and BOM are accepted | lexer specs | - | `lib/json5/lexer.rb` | covered |
| WS-002 | Whitespace / Number | Unicode whitespace is accepted after numeric tokens | number specs | - | `lib/json5/lexer.rb` | covered |
| COMMENT-001 | Comments | line and block comments are trivia | lexer specs | - | `lib/json5/lexer.rb` | covered |
| COMMENT-002 | Comments | unterminated block comments fail | - | lexer specs | `lib/json5/lexer.rb` | covered |
| IDENT-001 | IdentifierName | ASCII IdentifierName keys | lexer specs | - | `lib/json5/lexer.rb` | covered |
| IDENT-002 | IdentifierName | escaped identifiers validate start/part classes | lexer specs | lexer specs | `lib/json5/unicode_tables.rb` | covered |
| STRING-001 | StringLiteral | single and double quoted strings | lexer specs | - | `lib/json5/lexer.rb` | covered |
| STRING-002 | EscapeSequence | escapes and line continuation | lexer specs | lexer specs | `lib/json5/lexer.rb` | covered |
| STRING-003 | StringLiteral | U+2028/U+2029 diagnostics | lexer specs | - | `lib/json5/diagnostic.rb` | covered |
| NUMBER-001 | NumericLiteral | decimal, hexadecimal and special numbers | number specs | - | `lib/json5/lexer.rb` | covered |
| NUMBER-002 | NumericLiteral | malformed numbers and leading zeroes fail | - | number specs | `lib/json5/lexer.rb` | covered |
| NUMBER-003 | NumericLiteral | signed special numbers are atomic | number specs | number specs | `lib/json5/lexer.rb` | covered |
| NUMBER-004 | NumericLiteral / binary64 | hexadecimal float conversion is bounded and correctly rounded | number specs | - | `lib/json5/number_value.rb` | covered |
| OBJECT-001 | JSON5Member / JSON5Object | objects, keys and trailing comma | parser specs | parser specs | `grammar/json5.y` | covered |
| ARRAY-001 | JSON5Array | arrays and trailing comma | parser specs | parser specs | `grammar/json5.y` | covered |
| DUP-001 | API duplicate policy | duplicate key policies | API specs | API specs | `lib/json5/ruby_value_builder.rb` | covered |
| ENC-001 | Input encoding | invalid UTF-8 is rejected | - | lexer specs | `lib/json5/input.rb` | covered |
| UNICODE-001 | ECMAScript 5.1 IdentifierName | pinned Unicode 3.0.0 predicates match every BMP code point | unicode specs | unicode specs | `lib/json5/unicode_tables.rb` | covered |
| LIMIT-001 | API limits | configured limits fail early | - | API specs | `lib/json5/limits.rb` | covered |
| INPUT-001 | API load | load enforces limits even when a reader ignores chunk size | - | API specs | `lib/json5/parser.rb` | covered |
| API-001 | API option validation | load and Document reject invalid or unsupported options | - | API specs | `lib/json5/parser.rb` | covered |
| ERROR-001 | Error model | parser and builder errors expose source context | - | adversarial specs | `lib/json5/errors.rb` | covered |
| ERROR-002 | Error model | EOF diagnostics never extend beyond the source | - | adversarial specs | `lib/json5/lexer.rb` | covered |
| PERF-001 | Resource safety | literal token context is released after reduction | - | adversarial specs | `lib/json5/ruby_value_builder.rb` | covered |
| DOC-001 | Document mode | lossless document spans and trivia | document specs | - | `lib/json5/document_parser.rb` | covered |
