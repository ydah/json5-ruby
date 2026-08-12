# Architecture

The parser has four boundaries:

1. `JSON5::Input` validates UTF-8 and tracks byte and line position.
2. `JSON5::Lexer` implements JSON5 trivia, IdentifierName, strings, and numbers
   without regular expressions on the runtime hot path.
3. `JSON5::GeneratedParser` is the embedded Ibex LALR(1) parser for object,
   array, and top-level value structure.
4. `RubyValueBuilder` and `DocumentParser` expose fast Ruby values and the
   lossless document representation respectively.

The parser and lexer are instantiated for every parse. Immutable limits,
Unicode range tables, and value classes are safe to share across threads.

`script/generate_parser` is the only parser generation entry point. Generated
Ruby is never hand-edited; grammar changes regenerate the parser and all
verification evidence together.
