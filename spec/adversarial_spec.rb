# frozen_string_literal: true

RSpec.describe "JSON5 safety boundaries" do
  it "checks every configured limit below, at, above, and without its boundary" do
    cases = {
      max_input_bytes: ["null", 4, JSON5::LimitError],
      max_depth: ["[[0]]", 2, JSON5::DepthError],
      max_string_code_units: ["'abc'", 3, JSON5::LimitError],
      max_number_bytes: ["123", 3, JSON5::LimitError],
      max_comment_bytes: ["/**/0", 4, JSON5::LimitError],
      max_container_entries: ["[0,1]", 2, JSON5::LimitError]
    }

    cases.each do |name, (source, boundary, error_class)|
      below = JSON5::Limits.new(**{ name => boundary - 1 })
      at = JSON5::Limits.new(**{ name => boundary })
      above = JSON5::Limits.new(**{ name => boundary + 1 })
      unlimited = JSON5::Limits.new(**{ name => nil })

      expect { JSON5.parse(source, limits: below) }.to raise_error(error_class), "#{name} below boundary"
      expect { JSON5.parse(source, limits: at) }.not_to raise_error, "#{name} at boundary"
      expect { JSON5.parse(source, limits: above) }.not_to raise_error, "#{name} above boundary"
      expect { JSON5.parse(source, limits: unlimited) }.not_to raise_error, "#{name} unlimited"
    end
  end

  it "enforces depth, token, and container limits" do
    expect { JSON5.parse("[[0]]", limits: JSON5::Limits.new(max_depth: 1)) }.to raise_error(JSON5::DepthError)
    expect { JSON5.parse("'abc'", limits: JSON5::Limits.new(max_string_code_units: 2)) }.to raise_error(JSON5::LimitError)
    expect { JSON5.parse("/* abc */ 1", limits: JSON5::Limits.new(max_comment_bytes: 4)) }.to raise_error(JSON5::LimitError)
    expect { JSON5.parse("12345", limits: JSON5::Limits.new(max_number_bytes: 3)) }.to raise_error(JSON5::LimitError)
    expect { JSON5.parse("[1, 2]", limits: JSON5::Limits.new(max_container_entries: 1)) }.to raise_error(JSON5::LimitError)
  end

  it "enforces number limits while scanning" do
    input = JSON5::Input.new("123456", limits: JSON5::Limits.new(max_number_bytes: 2))
    lexer = JSON5::Lexer.new(input, limits: JSON5::Limits.new(max_number_bytes: 2))
    expect { lexer.next_token }.to raise_error(JSON5::LimitError) { |error|
      expect(error.code).to eq("maximum_number_size_exceeded")
    }
    expect(input.index).to eq(3)
  end

  it "keeps error excerpts bounded" do
    source = "1" * 10_000
    error = begin
      JSON5.parse(source, limits: JSON5::Limits.new(max_number_bytes: 100))
    rescue JSON5::Error => raised
      raised
    end
    expect(error.excerpt.bytesize).to be <= 81
  end

  it "attaches context to parser and builder errors" do
    syntax_error = begin
      JSON5.parse("{a:}", filename: "config.json5")
    rescue JSON5::Error => raised
      raised
    end
    expect(syntax_error.filename).to eq("config.json5")
    expect(syntax_error.excerpt).to eq("{a:}")

    duplicate_error = begin
      JSON5.parse("{a: 1, a: 2}", duplicate_keys: :error)
    rescue JSON5::Error => raised
      raised
    end
    expect(duplicate_error.byte_offset).to eq(7)
    expect(duplicate_error.excerpt).to include("a: 2")
  end

  it "does not retain literal token context after reduction" do
    source = "[#{Array.new(1_000, 'true').join(',')}]"
    input = JSON5::Input.new(source, limits: JSON5::Limits.unbounded)
    builder = JSON5::RubyValueBuilder.new(limits: JSON5::Limits.unbounded)
    lexer = JSON5::Lexer.new(input, limits: JSON5::Limits.unbounded)

    JSON5.const_get(:GeneratedParser, false).new(lexer, builder).parse_tokens

    expect(builder.instance_variable_get(:@value_tokens)).to be_empty
  end

  it "keeps input error context and valid EOF spans" do
    input_error = begin
      JSON5.parse("\xC3\x28".b.force_encoding(Encoding::UTF_8), filename: "config.json5")
    rescue JSON5::Error => error
      error
    end
    expect(input_error.filename).to eq("config.json5")
    expect(input_error.line).to eq(1)
    expect(input_error.column).to eq(1)

    limit_error = begin
      JSON5.parse("1234", filename: "config.json5", limits: JSON5::Limits.new(max_input_bytes: 3))
    rescue JSON5::Error => error
      error
    end
    expect(limit_error.filename).to eq("config.json5")
    expect(limit_error.line).to eq(1)
    expect(limit_error.column).to eq(4)

    utf8_boundary_error = begin
      JSON5.parse("あ1", limits: JSON5::Limits.new(max_input_bytes: 1))
    rescue JSON5::Error => error
      error
    end
    expect(utf8_boundary_error.line).to eq(1)
    expect(utf8_boundary_error.column).to eq(1)

    ["\"", "1e"].each do |source|
      error = begin
        JSON5.parse(source)
      rescue JSON5::Error => raised
        raised
      end
      expect(error.end_byte_offset).to be <= source.bytesize
    end
  end

  it "rejects malformed UTF-8 at every sequence boundary" do
    malformed = [
      "\x80",
      "\xc0\x80",
      "\xe0\x80\x80",
      "\xed\xa0\x80",
      "\xf0\x80\x80\x80",
      "\xf4\x90\x80\x80",
      "\xc2",
      "\xe2\x82",
      "\xf0\x9f\x98",
      "\xc2A",
      "\xe2(\xa1",
      "\xf0(\x8c\xbc"
    ].map { |bytes| bytes.b.force_encoding(Encoding::UTF_8) }

    malformed.each do |source|
      expect { JSON5.parse(source) }.to raise_error(JSON5::EncodingError), source.bytes.inspect
    end
  end

  it "preserves negative zero and special number semantics" do
    native = JSON5.parse("-0")
    float = JSON5.parse("-0", number_mode: :float)
    hex_float = JSON5.parse("-0x0", number_mode: :float)
    bits = ->(value) { [value].pack("G").unpack1("Q>") }
    expect(bits.call(native)).to eq(0x8000000000000000)
    expect(bits.call(float)).to eq(0x8000000000000000)
    expect(bits.call(hex_float)).to eq(0x8000000000000000)
    expect(JSON5.parse("Infinity")).to eq(Float::INFINITY)
    expect(JSON5.parse("-Infinity")).to eq(-Float::INFINITY)
    expect(JSON5.parse("NaN")).to be_nan
  end

  it "does not share parser state between threads" do
    sources = (1..8).map { |index| "{value: #{index}}" }
    values = sources.map { |source| Thread.new { JSON5.parse(source) } }.map(&:value)
    expect(values.map { |value| value["value"] }).to eq((1..8).to_a)
  end

  it "does not mix concurrent error locations" do
    sources = (1..16).map { |index| "\n" * index + "{value:}" }
    errors = sources.map do |source|
      Thread.new do
        JSON5.parse(source)
      rescue JSON5::ParseError => error
        error
      end
    end.map(&:value)

    expect(errors.map(&:line)).to eq((2..17).to_a)
    expect(errors.map(&:column)).to all(eq(8))
    expect(errors.map(&:byte_offset)).to eq((1..16).map { |index| index + 7 })
  end

  it "keeps representative allocation growth linear" do
    profiles = {
      punctuation: ->(size) { "[" + Array.new(size, "0").join(",") + "]" },
      ascii_strings: ->(size) { "[" + Array.new(size, '"ascii"').join(",") + "]" },
      escaped_strings: ->(size) { "[" + Array.new(size, '"\\n\\x41\\u0042"').join(",") + "]" },
      document: ->(size) { "[" + Array.new(size, "0").join(",") + "]" }
    }

    profiles.each do |name, source_for|
      allocations = [64, 128].map do |size|
        source = source_for.call(size)
        before = GC.stat(:total_allocated_objects)
        if name == :document
          JSON5.parse_document(source, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
        else
          JSON5.parse(source, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
        end
        GC.stat(:total_allocated_objects) - before
      end
      expect(allocations.last).to be < allocations.first * 3,
        "#{name} allocations grew superlinearly: #{allocations.inspect}"
    end
  end

  it "freezes deeply nested values without recursive traversal" do
    depth = 5_000
    source = ("[" * depth) + "0" + ("]" * depth)
    value = JSON5.parse(
      source,
      freeze: true,
      diagnostics: :ignore,
      limits: JSON5::Limits.unbounded
    )

    depth.times do
      expect(value).to be_frozen
      value = value.fetch(0)
    end
    expect(value).to eq(0)
  end

  it "does not intern object keys as symbols" do
    name = "key_#{Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)}"
    value = JSON5.parse("{#{name}: 1}")
    expect(value.keys).to eq([name])
    expect(value.keys.first).to be_a(String)
  end

  it "keeps the generated parser implementation private" do
    expect { JSON5::GeneratedParser }.to raise_error(NameError, /private constant/)
  end

  it "keeps diagnostics when a document callback is supplied" do
    callbacks = []
    document = JSON5.parse_document("'a\u2029b'", diagnostics: ->(diagnostic) { callbacks << diagnostic })
    expect(document.diagnostics.map(&:code)).to eq(["unescaped_paragraph_separator_in_string"])
    expect(callbacks.map(&:code)).to eq(["unescaped_paragraph_separator_in_string"])
    expect(callbacks.first.line).to eq(1)
    expect(callbacks.first.column).to eq(3)
  end

  it "collects document diagnostics while preserving every sink policy" do
    source = "'a\u2028b'"
    warning = "unescaped Unicode line separator in string (unescaped_line_separator_in_string)\n"

    default_document = nil
    expect { default_document = JSON5.parse_document(source) }.to output(warning).to_stderr
    expect(default_document.diagnostics.map(&:code)).to eq(["unescaped_line_separator_in_string"])
    expect { JSON5.parse(source) }.to output(warning).to_stderr

    array = []
    array_document = nil
    expect { array_document = JSON5.parse_document(source, diagnostics: array) }.not_to output.to_stderr
    expect(array.map(&:code)).to eq(["unescaped_line_separator_in_string"])
    expect(array_document.diagnostics.first).to equal(array.first)

    ignored_document = nil
    expect { ignored_document = JSON5.parse_document(source, diagnostics: :ignore) }.not_to output.to_stderr
    expect(ignored_document.diagnostics).to be_empty

    callbacks = []
    callback_document = JSON5.parse_document(source, diagnostics: ->(diagnostic) { callbacks << diagnostic })
    expect(callbacks.map(&:code)).to eq(["unescaped_line_separator_in_string"])
    expect(callback_document.diagnostics.first).to equal(callbacks.first)
  end

  it "includes filenames in builder diagnostics" do
    diagnostics = []
    JSON5.parse("'\\uD800'", filename: "config.json5", lone_surrogate: :replace, diagnostics: diagnostics)
    expect(diagnostics.first.filename).to eq("config.json5")
  end
end
