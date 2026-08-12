# frozen_string_literal: true

RSpec.describe "JSON5 work-plan conformance" do
  def lex(source)
    lexer = JSON5::Lexer.new(JSON5::Input.new(source), diagnostics: :ignore)
    tokens = []
    loop do
      token = lexer.next_token
      tokens << token
      break if token.kind == :EOF
    end
    tokens
  end

  it "VALUE-TOPLEVEL-001: accepts every top-level JSON5 value production" do
    sources = ["{}", "[]", %q{'text'}, "1", "true", "false", "null"]
    expect(sources.map { |source| JSON5.parse(source, diagnostics: :ignore) })
      .to eq([{}, [], "text", 1, true, false, nil])
  end

  it "TEXT-TRIVIA-001: accepts trailing whitespace and comments" do
    expect(JSON5.parse("null \t\v\f\r\n/* block */ // EOF", diagnostics: :ignore)).to be_nil
  end

  it "TEXT-SUFFIX-001: rejects punctuation suffix tokens after a value" do
    ["true]", "null,"].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }
        .to raise_error(JSON5::ParseError) { |error| expect(error.code).to eq("trailing_tokens") }
    end
  end

  it "OBJ-EMPTY-001: accepts empty objects and arrays" do
    expect(JSON5.parse("{}", diagnostics: :ignore)).to eq({})
    expect(JSON5.parse("[]", diagnostics: :ignore)).to eq([])
  end

  it "OBJ-SINGLE-001: accepts one object member and one array element" do
    expect(JSON5.parse("{a: 1}", diagnostics: :ignore)).to eq("a" => 1)
    expect(JSON5.parse("[1]", diagnostics: :ignore)).to eq([1])
  end

  it "OBJ-MULTIPLE-001: accepts multiple object members and array elements" do
    expect(JSON5.parse("{a: 1, b: 2}", diagnostics: :ignore)).to eq("a" => 1, "b" => 2)
    expect(JSON5.parse("[1, 2]", diagnostics: :ignore)).to eq([1, 2])
  end

  it "ARR-DOUBLE-COMMA-001: rejects a second array trailing comma" do
    expect { JSON5.parse("[1,,]", diagnostics: :ignore) }.to raise_error(JSON5::ParseError)
  end

  it "OBJ-NAMES-001: accepts quoted and unquoted member names" do
    expect(JSON5.parse(%q{{plain: 1, "not valid-key!": 2}}, diagnostics: :ignore))
      .to eq("plain" => 1, "not valid-key!" => 2)
  end

  it "WS-ASCII-001: accepts every ASCII JSON5 whitespace code point" do
    [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20].each do |codepoint|
      expect(JSON5.parse("#{codepoint.chr(Encoding::UTF_8)}null", diagnostics: :ignore)).to be_nil
    end
  end

  it "WS-ALL-ZS-001: accepts every pinned Unicode 3.0 space separator" do
    unicode_data = File.expand_path("../tool/unicode/UnicodeData-3.0.0.txt", __dir__)
    codepoints = File.foreach(unicode_data).filter_map do |line|
      fields = line.split(";")
      fields.fetch(0).to_i(16) if fields.fetch(2) == "Zs"
    end
    expect(codepoints).not_to be_empty
    codepoints.each do |codepoint|
      expect(JSON5.parse("#{codepoint.chr(Encoding::UTF_8)}null", diagnostics: :ignore)).to be_nil
    end
  end

  it "COMMENT-SIMPLE-001: treats a block comment as trivia" do
    expect(JSON5.parse("/* comment */null", diagnostics: :ignore)).to be_nil
  end

  it "COMMENT-SLASH-001: rejects a slash that does not start a comment" do
    expect { lex("/") }.to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("unexpected_character") }
  end

  it "COMMENT-TOKEN-BOUNDARY-001: rejects comments inside lexical tokens" do
    ["tr/* gap */ue", "0x/* gap */1", "+/* gap */1"].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::Error), source
    end
  end

  it "IDENT-ASCII-001: accepts ASCII letters, dollar signs, and underscores as starts" do
    expect(JSON5.parse("{a: 1, $: 2, _: 3}", diagnostics: :ignore)).to eq("a" => 1, "$" => 2, "_" => 3)
  end

  it "IDENT-DIGIT-001: accepts digits only as IdentifierName parts" do
    expect(JSON5.parse("{a0: 1}", diagnostics: :ignore)).to eq("a0" => 1)
    expect { JSON5.parse("{0a: 1}", diagnostics: :ignore) }.to raise_error(JSON5::LexError)
  end

  it "IDENT-COMBINING-001: accepts combining marks only as IdentifierName parts" do
    expect(JSON5.parse("{a\u0300: 1}", diagnostics: :ignore)).to eq("a\u0300" => 1)
    expect { JSON5.parse("{\u0300a: 1}", diagnostics: :ignore) }.to raise_error(JSON5::LexError)
  end

  it "IDENT-ZWNJ-ZWJ-001: accepts ZWNJ and ZWJ only as IdentifierName parts" do
    [0x200c, 0x200d].each do |codepoint|
      character = codepoint.chr(Encoding::UTF_8)
      expect(JSON5.parse("{a#{character}: 1}", diagnostics: :ignore)).to eq("a#{character}" => 1)
      expect { JSON5.parse("{#{character}a: 1}", diagnostics: :ignore) }.to raise_error(JSON5::LexError)
    end
  end

  it "IDENT-UNICODE-ESCAPE-001: accepts four-digit Unicode escapes by position" do
    expect(JSON5.parse(%q{{\u0061: 1, a\u0030: 2}}, diagnostics: :ignore)).to eq("a" => 1, "a0" => 2)
  end

  it "IDENT-ESCAPE-LENGTH-001: rejects malformed IdentifierName Unicode escapes" do
    %w[\u \u0 \u00 \u000 \u00G0 \x61 \u{61}].each do |identifier|
      expect { JSON5.parse("{#{identifier}: 1}", diagnostics: :ignore) }.to raise_error(JSON5::LexError), identifier
    end
  end

  it "IDENT-KEYWORD-SUFFIX-COMPLETE-001: treats truex and Infinityx as identifiers" do
    %w[truex Infinityx].each do |source|
      expect(lex(source).first.kind).to eq(:IDENTIFIER_NAME)
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::ParseError)
    end
  end

  it "IDENT-QUOTED-KEY-001: accepts arbitrary strings as quoted member names" do
    expect(JSON5.parse(%q{{"not an IdentifierName!": 1}}, diagnostics: :ignore))
      .to eq("not an IdentifierName!" => 1)
  end

  it "STRING-MISMATCH-001: rejects mismatched string delimiters" do
    [%q{'abc"}, %q{"abc'}].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::LexError), source
    end
  end

  it "STRING-QUOTE-PAIR-001: accepts both string quote delimiters" do
    expect(JSON5.parse(%q{'single'}, diagnostics: :ignore)).to eq("single")
    expect(JSON5.parse(%q{"double"}, diagnostics: :ignore)).to eq("double")
  end

  it "STRING-NAMED-ESCAPES-001: decodes every named escape" do
    source = "'" + ["\\'", '\\"', "\\\\", "\\b", "\\f", "\\n", "\\r", "\\t", "\\v"].join + "'"
    token = lex(source).first
    expect(token.value.code_units).to eq([0x27, 0x22, 0x5c, 0x08, 0x0c, 0x0a, 0x0d, 0x09, 0x0b])
  end

  it "STRING-NULL-DIGIT-001: rejects a null escape followed by a decimal digit" do
    [%q{'\00'}, %q{'\01'}].each do |source|
      expect { lex(source) }.to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("invalid_escape") }
    end
  end

  it "STRING-HEX-ESCAPE-001: decodes an exact two-digit hexadecimal escape" do
    expect(JSON5.parse(%q{'\x41'}, diagnostics: :ignore)).to eq("A")
  end

  it "STRING-UNICODE-ESCAPE-001: decodes an exact four-digit Unicode escape" do
    expect(JSON5.parse(%q{'\u0041'}, diagnostics: :ignore)).to eq("A")
  end

  it "STRING-NONESCAPE-001: accepts non-escape characters and escaped slash" do
    expect(JSON5.parse(%q{'\A\/'}, diagnostics: :ignore)).to eq("A/")
  end

  it "STRING-DECIMAL-ESCAPE-001: rejects every decimal escape from one through nine" do
    (1..9).each do |digit|
      expect { JSON5.parse("'\\#{digit}'", diagnostics: :ignore) }
        .to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("invalid_escape") }
    end
  end

  it "STRING-CONTINUATION-001: accepts all five line-continuation sequences" do
    ["\n", "\r", "\r\n", "\u2028", "\u2029"].each do |terminator|
      expect(JSON5.parse("'a\\#{terminator}b'", diagnostics: :ignore)).to eq("ab")
    end
  end

  it "STRING-RAW-LINE-001: rejects unescaped LF and CR in strings" do
    ["\n", "\r", "\r\n"].each do |terminator|
      expect { JSON5.parse("'a#{terminator}b'", diagnostics: :ignore) }.to raise_error(JSON5::LexError)
    end
  end

  it "STRING-SURROGATE-PAIR-001: combines a valid UTF-16 surrogate pair" do
    expect(JSON5.parse(%q{'\uD83D\uDE00'}, diagnostics: :ignore)).to eq("😀")
  end

  it "STRING-CONTROL-001: preserves unescaped NUL and non-line control characters" do
    source = "'\u0000\u0001\u001f'"
    expect(JSON5.parse(source, diagnostics: :ignore).codepoints).to eq([0, 1, 0x1f])
  end

  it "STRING-UNTERMINATED-001: rejects unterminated quotes and terminal backslashes" do
    ["'abc", "'abc\\"].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::LexError), source
    end
  end

  it "NUMBER-INTEGER-001: accepts zero and non-zero decimal integers" do
    expect(%w[0 1 42].map { |source| JSON5.parse(source, diagnostics: :ignore) }).to eq([0, 1, 42])
  end

  it "NUMBER-DECIMAL-SHAPES-001: accepts every required decimal point shape" do
    sources = %w[1.0 .1 1. 1.e2]
    expect(sources.map { |source| JSON5.parse(source, diagnostics: :ignore) })
      .to eq([1.0, 0.1, 1.0, 100.0])
  end

  it "NUMBER-EXPONENT-CASE-001: accepts every exponent case and sign form" do
    sources = %w[1e2 1e+2 1e-2 1E2 1E+2 1E-2]
    expect(sources.map { |source| JSON5.parse(source, diagnostics: :ignore) })
      .to eq([100.0, 100.0, 0.01, 100.0, 100.0, 0.01])
  end

  it "NUMBER-MALFORMED-HEX-001: rejects hexadecimal prefixes without digits" do
    %w[0x 0X 0xG].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::LexError), source
    end
  end

  it "NUMBER-FINITE-SIGNS-001: accepts explicit signs on every finite number shape" do
    sources = %w[+1 -1 +.5 -.5 +0xF -0Xf]
    expect(sources.map { |source| JSON5.parse(source, diagnostics: :ignore) })
      .to eq([1, -1, 0.5, -0.5, 15, -15])
  end

  it "NUMBER-SPECIAL-CASE-001: rejects case-mismatched Infinity and NaN spellings" do
    %w[infinity INFINITY nan NAN].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::ParseError), source
    end
  end

  it "NUMBER-SPECIAL-SIGNS-COMPLETE-001: accepts every Infinity and NaN sign form" do
    infinities = %w[Infinity +Infinity -Infinity].map { |source| JSON5.parse(source, diagnostics: :ignore) }
    nan_values = %w[NaN +NaN -NaN].map { |source| JSON5.parse(source, diagnostics: :ignore) }
    expect(infinities).to eq([Float::INFINITY, Float::INFINITY, -Float::INFINITY])
    expect(nan_values).to all(be_nan)
  end

  it "NUMBER-TOKEN-BOUNDARY-001: rejects invalid numeric and special-number suffixes" do
    %w[1a 0x1g NaNx +Infinityx].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::Error), source
    end
  end

  it "NUMBER-SIGN-TRIVIA-001: rejects whitespace and comments between sign and body" do
    ["+ 1", "-\n1", "+/* gap */1", "-// gap\n1"].each do |source|
      expect { JSON5.parse(source, diagnostics: :ignore) }.to raise_error(JSON5::Error), source
    end
  end
end
