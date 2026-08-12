# frozen_string_literal: true

RSpec.describe JSON5::Lexer do
  it "uses a frozen complete ASCII classification table" do
    table = JSON5::ASCIIClassification::TABLE

    expect(table.length).to eq(256)
    expect(table).to be_frozen
    expect(table).to all(be_a(Integer))
    expect(table.fetch(?a.ord) & JSON5::ASCIIClassification::IDENTIFIER_START).not_to eq(0)
    expect(table.fetch(?0.ord) & JSON5::ASCIIClassification::IDENTIFIER_START).to eq(0)
  end

  def tokens(source, **options)
    lexer = described_class.new(JSON5::Input.new(source, limits: options.fetch(:limits, JSON5::Limits.default)), **options)
    result = []
    loop do
      token = lexer.next_token
      result << token
      break if token.kind == :EOF
    end
    result
  end

  it "lexes punctuation, comments, whitespace, and values" do
    result = tokens("\uFEFF /* comment */ {a: 1, // line\n b: [true, null,],}")
    expect(result.map(&:kind)).to eq(["{", :IDENTIFIER_NAME, ":", :NUMBER, ",", :IDENTIFIER_NAME, ":", "[", :TRUE, ",", :NULL, ",", "]", ",", "}", :EOF])
  end

  it "does not classify escaped keywords as literals" do
    expect(tokens("tr\\u0075e").first.kind).to eq(:IDENTIFIER_NAME)
  end

  it "supports Unicode identifiers while rejecting non-identifiers" do
    expect(tokens("π").first.kind).to eq(:IDENTIFIER_NAME)
    expect(tokens("a\\u200c").first.kind).to eq(:IDENTIFIER_NAME)
    expect { tokens("\\u037f") }.to raise_error(JSON5::LexError)
    expect { tokens("1name") }.to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("invalid_number") }
  end

  it "validates every IdentifierName escape boundary by decoded position" do
    expect(tokens("\\u0061").first.value.to_utf8).to eq("a")
    expect(tokens("a\\u0030").first.value.to_utf8).to eq("a0")
    expect(tokens("a\\u0300").first.value.to_utf8).to eq("a\u0300")
    expect(tokens("a\\u200c").first.value.to_utf8).to eq("a\u200c")

    %w[\\u0030a a\\u002Da \\x61 \\u{61} \\u061 \\u0300a \\u200ca].each do |source|
      expect { tokens(source) }.to raise_error(JSON5::LexError), source
    end
  end

  it "locates invalid identifier characters at their source span" do
    expect { tokens("\\u0021") }.to raise_error(JSON5::LexError) { |error|
      expect(error.code).to eq("invalid_identifier_character")
      expect([error.byte_offset, error.end_byte_offset, error.line, error.column]).to eq([0, 6, 1, 1])
    }
    expect { tokens("𐀀") }.to raise_error(JSON5::LexError) { |error|
      expect(error.code).to eq("invalid_identifier_character")
      expect([error.byte_offset, error.end_byte_offset, error.line, error.column]).to eq([0, 4, 1, 1])
    }
  end

  it "supports JSON5 strings and line continuations" do
    token = tokens("'a\\A\\x42\\u0043\\\n b'").first
    expect(token.value.code_units).to eq([97, 65, 66, 67, 32, 98])

    expect(tokens(%q{'\\/\\z'}).first.value.to_utf8).to eq("/z")
    ["\n", "\r", "\r\n", "\u2028", "\u2029"].each do |terminator|
      source = "'a\\#{terminator}b'"
      expect(tokens(source).first.value.to_utf8).to eq("ab"), terminator.dump
    end
  end

  it "bulk-consumes unescaped ASCII string prefixes without codepoint decoding" do
    source = %q{"abcdefghijklmnopqrstuvwxyz"}
    input = JSON5::Input.new(source, limits: JSON5::Limits.unbounded)
    lexer = described_class.new(input, limits: JSON5::Limits.unbounded)

    expect(input).not_to receive(:consume_codepoint)
    expect(lexer.next_token.value.to_utf8).to eq("abcdefghijklmnopqrstuvwxyz")
  end

  it "preserves limits and slow-path decoding after an ASCII prefix" do
    expect { tokens(%q{"abcdef"}, limits: JSON5::Limits.new(max_string_code_units: 5)) }
      .to raise_error(JSON5::LimitError) { |error| expect(error.byte_offset).to eq(7) }
    expect(tokens(%q{"ascii\né"}).first.value.to_utf8).to eq("ascii\né")
  end

  it "warns for unescaped Unicode separators in strings" do
    diagnostics = []
    token = tokens("\"a\u2028b\"", diagnostics: diagnostics).first
    expect(token.value.code_units).to eq([97, 0x2028, 98])
    expect(diagnostics.map(&:code)).to eq(["unescaped_line_separator_in_string"])

    escaped_diagnostics = []
    expect(tokens(%q{"a\u2028b\u2029c"}, diagnostics: escaped_diagnostics).first.value.to_utf8)
      .to eq("a\u2028b\u2029c")
    expect(escaped_diagnostics).to be_empty
  end

  it "rejects malformed comments and escapes" do
    expect { tokens("/*") }.to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("unterminated_comment") }
    expect { tokens("'\\1'") }.to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("invalid_escape") }
    %w['\\00' '\\01'].each do |source|
      expect { tokens(source) }.to raise_error(JSON5::LexError) { |error| expect(error.code).to eq("invalid_escape") }
    end
  end

  it "counts complete comments against max_comment_bytes" do
    expect { tokens("/**/1", limits: JSON5::Limits.new(max_comment_bytes: 3)) }
      .to raise_error(JSON5::LimitError) { |error| expect(error.code).to eq("maximum_comment_size_exceeded") }
    expect(tokens("/**/1", limits: JSON5::Limits.new(max_comment_bytes: 4)).map(&:kind))
      .to eq([:NUMBER, :EOF])
  end

  it "rejects invalid UTF-8" do
    source = "あ\r\n\xC3\x28".b.force_encoding(Encoding::UTF_8)
    expect { JSON5::Input.new(source) }.to raise_error(JSON5::EncodingError) { |error|
      expect(error.byte_offset).to eq(5)
      expect(error.end_byte_offset).to eq(6)
      expect(error.line).to eq(2)
      expect(error.column).to eq(1)
      expect(error.excerpt).to include("�(")
    }
  end
end
