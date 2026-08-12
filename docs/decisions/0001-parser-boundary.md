# Parser boundary

- The public namespace is `JSON5` and the runtime has no third-party dependency.
- Ibex 0.3.0 is a development/build dependency only.
- JSON5 structure is represented by a conflict-free LALR grammar; lexical rules are handled by the dedicated byte-oriented lexer.
- The generated parser is checked into the repository and regenerated only through `script/generate_parser`.
- Strict JSON5 syntax is the default. Extensions require an explicit option and are not part of the conformance claim.
- Ruby value mode and lossless `Document` mode use the same token contract and separate builders.
- Input is UTF-8 or US-ASCII only. Keys are never converted to symbols.
- Ibex's embedded generated runtime contains static `eval`/`class_eval` calls
  for grammar actions; they contain repository-controlled grammar text only.
  User source is tokenized as data and is never evaluated as Ruby code.
