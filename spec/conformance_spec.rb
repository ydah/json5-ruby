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
    "parse" => JSON5::ParseError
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
    else
      raise ArgumentError, "unsupported assertion type: #{expectation.fetch("type").inspect}"
    end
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
        actual = JSON5.parse(
          source,
          diagnostics: diagnostics,
          limits: JSON5::Limits.unbounded
        )

        expect_typed_value(actual, fixture.fetch("expectation"))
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
