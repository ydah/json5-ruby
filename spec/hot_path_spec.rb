# frozen_string_literal: true

RSpec.describe "JSON5 lexer hot paths" do
  def flag_set?(flags, flag)
    !(flags & flag).zero?
  end

  def allocated_objects
    GC.start
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  end

  def lex_string(source, limits: JSON5::Limits.default, diagnostics: :ignore)
    input = JSON5::Input.new(source, limits: limits)
    described_class = JSON5::Lexer
    described_class.new(input, limits: limits, diagnostics: diagnostics).next_token
  end

  it "freezes and exhaustively classifies all 256 byte values" do
    classification = JSON5::ASCIIClassification
    table = classification::TABLE

    expect(table.length).to eq(256)
    expect(table).to be_frozen

    table.each_index do |byte|
      flags = table.fetch(byte)
      whitespace = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20].include?(byte)
      digit = byte.between?(0x30, 0x39)
      hex_digit = digit || byte.between?(0x41, 0x46) || byte.between?(0x61, 0x66)
      identifier_start = byte == 0x24 || byte == 0x5f ||
        byte.between?(0x41, 0x5a) || byte.between?(0x61, 0x7a)
      identifier_part = identifier_start || digit

      message = "byte #{byte}"
      expect(flag_set?(flags, classification::WHITESPACE)).to eq(whitespace), message
      expect(flag_set?(flags, classification::DIGIT)).to eq(digit), message
      expect(flag_set?(flags, classification::HEX_DIGIT)).to eq(hex_digit), message
      expect(flag_set?(flags, classification::IDENTIFIER_START)).to eq(identifier_start), message
      expect(flag_set?(flags, classification::IDENTIFIER_PART)).to eq(identifier_part), message
      expect(flag_set?(flags, classification::QUOTE)).to eq([0x22, 0x27].include?(byte)), message
      expect(flag_set?(flags, classification::PUNCTUATOR)).to eq([0x7b, 0x7d, 0x5b, 0x5d, 0x3a, 0x2c].include?(byte)), message
      expect(flag_set?(flags, classification::SLASH)).to eq(byte == 0x2f), message
      expect(flag_set?(flags, classification::BACKSLASH)).to eq(byte == 0x5c), message
      expect(flag_set?(flags, classification::LINE_TERMINATOR)).to eq([0x0a, 0x0d].include?(byte)), message
    end
  end

  it "bulk-decodes unescaped ASCII while preserving token and error positions" do
    token = lex_string(%q{"plain ' ASCII"})
    expect(token.value.code_units).to eq(%q{plain ' ASCII}.bytes)
    expect([token.start_byte, token.end_byte, token.line, token.column])
      .to eq([0, 15, 1, 1])

    limits = JSON5::Limits.new(max_string_code_units: 4)
    expect { lex_string(%q{"abcde"}, limits: limits) }.to raise_error(JSON5::LimitError) { |error|
      expect(error.code).to eq("maximum_string_size_exceeded")
      expect([error.byte_offset, error.end_byte_offset, error.line, error.column]).to eq([6, 7, 1, 7])
    }

    expect { lex_string(%Q{"abc\n}) }.to raise_error(JSON5::LexError) { |error|
      expect(error.code).to eq("unterminated_string")
      expect([error.byte_offset, error.end_byte_offset, error.line, error.column]).to eq([4, 5, 1, 5])
    }
  end

  it "switches to the slow path without changing code units, diagnostics, or escape spans" do
    prefix = "a" * 64
    source = %Q{"#{prefix}\\x42é😀 \\n"}
    diagnostics = []
    token = lex_string(source, diagnostics: diagnostics)

    expect(token.value.code_units).to eq(prefix.bytes + [0x42, 0xe9, 0xd83d, 0xde00, 0x2028, 0x0a])
    expect(diagnostics.map { |diagnostic| [diagnostic.code, diagnostic.byte_offset, diagnostic.end_byte_offset] })
      .to eq([["unescaped_line_separator_in_string", 75, 78]])

    node = JSON5.parse_document(source, diagnostics: :ignore).root
    expect(node.escape_spans.map { |span| source.byteslice(span.start_byte...span.end_byte) })
      .to eq(["\\x42", "\\n"])
    expect(node.escape_spans.map { |span| [span.start_byte, span.end_byte] })
      .to eq([[65, 69], [78, 80]])
  end

  it "keeps lexer allocations independent of an unescaped ASCII string's length" do
    short_source = %Q{"#{"a" * 32}"}
    long_source = %Q{"#{"a" * 16_384}"}
    3.times { lex_string(short_source) }
    3.times { lex_string(long_source) }

    short_allocations = 5.times.map { allocated_objects { lex_string(short_source) } }.min
    long_allocations = 5.times.map { allocated_objects { lex_string(long_source) } }.min

    expect(long_allocations).to be <= short_allocations + 4
  end
end

RSpec.describe "JSON5 hexadecimal conversion hot path" do
  def allocated_objects
    GC.start
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  end

  it "handles signs and arbitrarily long zero prefixes without regular-expression matching" do
    {
      "0x0000000000000000" => 0.0,
      "+0X0000000000000001" => 1.0,
      "-0x0000000000000000" => -0.0,
      "-0X000000000000000f" => -15.0
    }.each do |source, expected|
      actual = JSON5::NumberValue.new(source).to_f
      expect(actual).to eq(expected), source
      expect([actual].pack("G")).to eq([expected].pack("G")), source
    end
  end

  it "converts hexadecimal values without allocating substrings or match data" do
    value = JSON5::NumberValue.new("-0x#{"0" * 4_096}123456789abcdef")
    3.times { value.to_f }

    allocations = 5.times.map { allocated_objects { value.to_f } }.min
    expect(allocations).to be <= 3
  end
end
