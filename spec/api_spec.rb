# frozen_string_literal: true

RSpec.describe "JSON5 public API" do
  it "supports all duplicate key policies" do
    source = '{a: 1, "a": 2, \\u0061: 3}'
    expect(JSON5.parse(source, duplicate_keys: :last)).to eq("a" => 3)
    expect(JSON5.parse(source, duplicate_keys: :first)).to eq("a" => 1)
    expect { JSON5.parse(source, duplicate_keys: :error) }.to raise_error(JSON5::DuplicateKeyError)
    preserved = JSON5.parse(source, duplicate_keys: :preserve)
    expect(preserved.members.map(&:key)).to eq(%w[a a a])
    expect(preserved.members.map(&:value)).to eq([1, 2, 3])
  end

  it "optionally diagnoses discarded duplicate keys" do
    %i[last first].each do |policy|
      diagnostics = []
      JSON5.parse(
        "{a: 1, a: 2}",
        duplicate_keys: policy,
        warn_duplicate_keys: true,
        diagnostics: diagnostics
      )
      expect(diagnostics.map(&:code)).to eq(["duplicate_key"])
      expect([diagnostics.first.byte_offset, diagnostics.first.end_byte_offset]).to eq([7, 8])
    end

    diagnostics = []
    JSON5.parse("{a: 1, a: 2}", duplicate_keys: :last, diagnostics: diagnostics)
    expect(diagnostics).to be_empty
  end

  it "supports exact string and lexeme modes" do
    value = JSON5.parse("'\\uD800'", string_mode: :code_units)
    expect(value).to be_a(JSON5::ECMAString)
    expect(value.code_units).to eq([0xd800])
    number = JSON5.parse("0x2a", number_mode: :lexeme)
    expect(number).to be_a(JSON5::NumberValue)
    expect(number.raw).to eq("0x2a")
  end

  it "preserves lone-surrogate keys with the preserve policy" do
    value = JSON5.parse('{"\\uD800": 1}', duplicate_keys: :preserve)
    key = JSON5::ECMAString.new([0xd800])
    expect(value.members.first.key).to eq(key)
    expect(value[key]).to eq(1)
  end

  it "uses one exact key representation for literal and quoted names" do
    value = JSON5.parse("{Infinity: 1, 'Infinity': 2}", string_mode: :code_units, duplicate_keys: :preserve)
    keys = value.members.map(&:key)
    expect(keys).to all(be_a(JSON5::ECMAString))
    expect(keys[0]).to eq(keys[1])
  end

  it "loads from an IO and enforces input limits" do
    expect(JSON5.load(StringIO.new("{a: 1}"))).to eq("a" => 1)
    limits = JSON5::Limits.new(max_input_bytes: 3)
    expect { JSON5.parse("1234", limits: limits) }.to raise_error(JSON5::LimitError)

    oversized_reader = Object.new
    oversized_reader.define_singleton_method(:read) { |_size| "123456789" }
    expect { JSON5.load(oversized_reader, filename: "input.json5", limits: limits) }.to raise_error(JSON5::LimitError) { |error|
      expect(error.code).to eq("maximum_input_size_exceeded")
      expect(error.byte_offset).to eq(3)
      expect(error.filename).to eq("input.json5")
      expect([error.line, error.column]).to eq([1, 4])
    }

    multiline_reader = Object.new
    multiline_reader.define_singleton_method(:read) { |_size| "ab\ncd" }
    expect { JSON5.load(multiline_reader, limits: limits) }.to raise_error(JSON5::LimitError) { |error|
      expect([error.line, error.column]).to eq([2, 1])
    }

    hostile_reader = Object.new
    hostile_reader.define_singleton_method(:read) { |_size| "x" * 10_000 }
    expect { JSON5.load(hostile_reader, limits: limits) }.to raise_error(JSON5::LimitError) { |error|
      expect(error.excerpt.bytesize).to be <= 81
      expect(error.end_byte_offset).to eq(4)
    }

    exact_reader = Object.new
    exact_reader.define_singleton_method(:read) { |_size| "1234" }
    expect { JSON5.load(exact_reader, limits: limits) }.to raise_error(JSON5::LimitError) { |error|
      expect(error.end_byte_offset).to eq(4)
    }
  end

  it "keeps IO encoding and limit locations independent of read strategy" do
    invalid_ascii = "\xC2\xA0null".b.force_encoding(Encoding::US_ASCII)
    [JSON5::Limits.default, JSON5::Limits.unbounded].each do |limits|
      expect { JSON5.load(StringIO.new(invalid_ascii), limits: limits) }
        .to raise_error(JSON5::EncodingError) { |error| expect(error.code).to eq("invalid_encoding") }
    end

    limits = JSON5::Limits.new(max_input_bytes: 1)
    expect { JSON5.load(StringIO.new("é"), limits: limits) }
      .to raise_error(JSON5::LimitError) { |error| expect([error.line, error.column]).to eq([1, 1]) }

    source = "123456789"
    direct = begin
      JSON5.parse(source, limits: JSON5::Limits.new(max_input_bytes: 3))
    rescue JSON5::LimitError => error
      error
    end
    loaded = begin
      JSON5.load(StringIO.new(source), limits: JSON5::Limits.new(max_input_bytes: 3))
    rescue JSON5::LimitError => error
      error
    end
    expect([
      direct.byte_offset, direct.end_byte_offset, direct.line, direct.column, direct.excerpt
    ]).to eq([
      loaded.byte_offset, loaded.end_byte_offset, loaded.line, loaded.column, loaded.excerpt
    ])
  end

  it "rejects unknown options rather than silently ignoring them" do
    expect { JSON5.parse("null", typo: true) }.to raise_error(ArgumentError)
  end

  it "validates load and document configuration at the API boundary" do
    expect { JSON5.load(StringIO.new("1"), limits: Object.new) }
      .to raise_error(ArgumentError, /limits must be/)
    expect { JSON5.parse_document("1", limits: Object.new) }
      .to raise_error(ArgumentError, /limits must be/)
    expect { JSON5.parse_document("1", preserve_trivia: "yes") }
      .to raise_error(ArgumentError, /preserve_trivia must be/)
    expect { JSON5.parse_document("1", number_mode: :float) }
      .to raise_error(ArgumentError, /unknown options: number_mode/)
    expect { JSON5.parse("1", preserve_trivia: true) }
      .to raise_error(ArgumentError, /unknown options: preserve_trivia/)
    expect { JSON5.parse("1", freeze: "yes") }
      .to raise_error(ArgumentError, /freeze must be/)
    expect { JSON5.parse("1", warn_duplicate_keys: "yes") }
      .to raise_error(ArgumentError, /warn_duplicate_keys must be/)

    reader = Object.new
    reads = 0
    reader.define_singleton_method(:read) do |*_args|
      reads += 1
      "1"
    end
    expect { JSON5.load(reader, number_mode: :unsupported) }
      .to raise_error(ArgumentError, /number_mode must be/)
    expect(reads).to eq(0)
  end

  it "rejects unsupported IO encodings before parsing" do
    [Encoding::ISO_8859_1, Encoding::Shift_JIS].each do |encoding|
      source = "1".encode(encoding)
      reader = Object.new
      reader.define_singleton_method(:read) { |_size| source }
      expect { JSON5.load(reader, filename: "encoded.json5") }
        .to raise_error(JSON5::EncodingError, /UTF-8 or US-ASCII/) { |error|
          expect(error.code).to eq("invalid_encoding")
          expect(error.filename).to eq("encoded.json5")
        }
    end

    binary_source = "1".b
    binary_reader = Object.new
    binary_reader.define_singleton_method(:read) { |_size| binary_source }
    expect { JSON5.load(binary_reader) }
      .to raise_error(JSON5::EncodingError, /UTF-8 or US-ASCII/)
  end
end
