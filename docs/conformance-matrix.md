# JSON5 1.0.0 conformance matrix

The matrix tracks the behavior required by the JSON5 1.0.0 specification and the
ECMAScript 5.1 lexical rules used by it.

| ID | Requirement | Positive coverage | Negative coverage | Status |
|---|---|---|---|---|
| TEXT-001 | one top-level value is required | parser specs | parser specs | covered |
| TEXT-002 | trailing tokens are rejected | - | parser specs | covered |
| WS-001 | JSON5 whitespace and BOM are accepted | lexer specs | - | covered |
| WS-002 | Unicode whitespace is accepted after numeric tokens | number specs | - | covered |
| COMMENT-001 | line and block comments are trivia | lexer specs | - | covered |
| COMMENT-002 | unterminated block comments fail | - | lexer specs | covered |
| IDENT-001 | ASCII IdentifierName keys | lexer specs | - | covered |
| IDENT-002 | escaped identifiers validate start/part classes | lexer specs | lexer specs | covered |
| STRING-001 | single and double quoted strings | lexer specs | - | covered |
| STRING-002 | escapes and line continuation | lexer specs | lexer specs | covered |
| STRING-003 | U+2028/U+2029 diagnostics | lexer specs | - | covered |
| NUMBER-001 | decimal, hexadecimal and special numbers | number specs | - | covered |
| NUMBER-002 | malformed numbers and leading zeroes fail | - | number specs | covered |
| NUMBER-003 | signed special numbers are atomic | number specs | number specs | covered |
| NUMBER-004 | hexadecimal float conversion is bounded and correctly rounded | number specs | - | covered |
| OBJECT-001 | objects, keys and trailing comma | parser specs | parser specs | covered |
| ARRAY-001 | arrays and trailing comma | parser specs | parser specs | covered |
| DUP-001 | duplicate key policies | API specs | API specs | covered |
| ENC-001 | invalid UTF-8 is rejected | - | lexer specs | covered |
| UNICODE-001 | pinned Unicode 3.0.0 predicates match every BMP code point | unicode specs | unicode specs | covered |
| LIMIT-001 | configured limits fail early | - | API specs | covered |
| INPUT-001 | load enforces limits even when a reader ignores chunk size | - | API specs | covered |
| ERROR-001 | parser and builder errors expose source context | - | adversarial specs | covered |
| DOC-001 | lossless document spans and trivia | document specs | - | covered |
