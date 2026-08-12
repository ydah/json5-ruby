# frozen_string_literal: true

require "yaml"

RSpec.describe "JSON5 1.0.0 specification-derived conformance fixtures" do
  FIXTURE_ROOT = File.expand_path("fixtures/conformance", __dir__)
  MANIFEST_PATH = File.join(FIXTURE_ROOT, "cases.yml")
  MANIFEST = YAML.safe_load(
    File.read(MANIFEST_PATH),
    permitted_classes: [],
    permitted_symbols: [],
    aliases: false,
    filename: MANIFEST_PATH
  ).freeze
  CASES = MANIFEST.fetch("cases").freeze
  ERROR_CLASSES = {
    "encoding" => JSON5::EncodingError,
    "lex" => JSON5::LexError,
    "parse" => JSON5::ParseError,
    "conversion" => JSON5::ConversionError
  }.freeze
  OPTION_VALUES = {
    "string_mode" => { "code_units" => :code_units },
    "number_mode" => { "float" => :float }
  }.freeze

  def fixture_source(relative_path)
    path = File.expand_path(relative_path, FIXTURE_ROOT)
    unless path.start_with?("#{FIXTURE_ROOT}#{File::SEPARATOR}")
      raise ArgumentError, "fixture path escapes conformance root: #{relative_path.inspect}"
    end

    File.binread(path).force_encoding(Encoding::UTF_8)
  end

  def expect_typed_value(actual, expectation)
    case expectation.fetch("type")
    when "equal"
      expect(actual).to eq(expectation.fetch("value"))
    when "infinity"
      expected = expectation.fetch("sign").negative? ? -Float::INFINITY : Float::INFINITY
      expect(actual).to eq(expected)
    when "nan"
      expect(actual).to be_a(Float)
      expect(actual).to be_nan
    when "negative_zero"
      expect(actual).to be_a(Float)
      expect(actual).to be_zero
      expect(1.0 / actual).to eq(-Float::INFINITY)
    when "string_codepoints_sequence"
      expect(actual).to be_an(Array)
      expect(actual.map { |string| string.codepoints }).to eq(expectation.fetch("value"))
    when "utf16_code_units"
      expect(actual).to be_a(JSON5::ECMAString)
      expect(actual.code_units).to eq(expectation.fetch("value"))
    when "float_bits"
      expect(actual).to be_a(Float)
      expect([actual].pack("G").unpack1("H*")).to eq(expectation.fetch("value"))
    else
      raise ArgumentError, "unsupported assertion type: #{expectation.fetch("type").inspect}"
    end
  end

  def parse_options(fixture)
    fixture.fetch("options", {}).to_h do |name, value|
      [name.to_sym, OPTION_VALUES.fetch(name).fetch(value)]
    end
  end

  def expect_duplicate_policies(source, expectation)
    %w[last first].each do |policy|
      actual = JSON5.parse(
        source,
        duplicate_keys: policy.to_sym,
        diagnostics: :ignore,
        limits: JSON5::Limits.unbounded
      )
      expect(actual).to eq(expectation.fetch(policy))
    end

    preserved = JSON5.parse(
      source,
      duplicate_keys: :preserve,
      diagnostics: :ignore,
      limits: JSON5::Limits.unbounded
    )
    expect(preserved).to be_a(JSON5::ObjectValue)
    expect(preserved.members.map { |member| [member.key, member.value] }).to eq(expectation.fetch("preserve"))
    expect do
      JSON5.parse(source, duplicate_keys: :error, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
    end.to raise_error(JSON5::DuplicateKeyError) { |error| expect(error.code).to eq(expectation.fetch("error_code")) }
  end

  CASES.each do |fixture|
    fixture_id = fixture.fetch("id")

    it "#{fixture_id}: #{fixture.fetch("description")}" do
      source = fixture_source(fixture.fetch("source_file"))

      if fixture.fetch("kind") == "negative"
        error = fixture.fetch("error")
        error_class = ERROR_CLASSES.fetch(error.fetch("class"))

        expect do
          JSON5.parse(source, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
        end.to raise_error(error_class) { |raised| expect(raised.code).to eq(error.fetch("code")) }
      else
        diagnostics = []
        expectation = fixture.fetch("expectation")
        if expectation.fetch("type") == "duplicate_policies"
          expect_duplicate_policies(source, expectation)
          next
        end
        actual = JSON5.parse(
          source,
          diagnostics: diagnostics,
          limits: JSON5::Limits.unbounded,
          **parse_options(fixture)
        )

        expect_typed_value(actual, expectation)
        expected_diagnostics = fixture.fetch("diagnostics", [])
        expect(diagnostics.length).to eq(expected_diagnostics.length)
        diagnostics.zip(expected_diagnostics).each do |diagnostic, expected|
          expect(diagnostic.code).to eq(expected.fetch("code"))
          expect(diagnostic.byte_offset).to eq(expected.fetch("byte_offset"))
          expect(diagnostic.end_byte_offset).to eq(expected.fetch("end_byte_offset"))
        end
      end
    end
  end
end
