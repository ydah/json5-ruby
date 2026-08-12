# frozen_string_literal: true

require "yaml"

RSpec.describe "JSON5 number lexing" do
  def first_token(source)
    JSON5::Lexer.new(JSON5::Input.new(source), diagnostics: :ignore).next_token
  end

  it "keeps signed special numbers in one token" do
    expect(first_token("-Infinity").value).to eq("-Infinity")
    expect(first_token("+NaN").value).to eq("+NaN")
  end

  it "enforces number limits for unsigned special numbers" do
    limits = JSON5::Limits.new(max_number_bytes: 1)
    %w[Infinity NaN].each do |source|
      expect { JSON5.parse(source, limits: limits) }
        .to raise_error(JSON5::LimitError, /number exceeds max_number_bytes/)
    end
  end

  it "accepts JSON5 decimal and hexadecimal forms" do
    expect(%w[0 1 1. 0.5 .5 1.e2 0x2A -0].map { |source| first_token(source).value }).to eq(%w[0 1 1. 0.5 .5 1.e2 0x2A -0])
  end

  it "converts leading and trailing decimal points on every supported Ruby" do
    expected = [1.0, 100.0, 0.5, -0.5, 0.01, -0.0]
    sources = %w[1. 1.e2 .5 -.5 1.e-2 -0.]

    expect(sources.map { |source| JSON5.parse(source) }).to eq(expected)
    expect(sources.map { |source| JSON5.parse(source, number_mode: :float) }).to eq(expected)
    expect([JSON5.parse("-0.")].pack("G").unpack1("Q>")).to eq(0x8000000000000000)
  end

  it "rejects malformed boundaries" do
    %w[01 -00 -01 +00 +01 1a 0x 1e +/*x*/1].each do |source|
      expect { first_token(source) }.to raise_error(JSON5::Error)
    end
  end

  it "accepts Unicode whitespace after a number" do
    ["\u00a0", "\u2028", "\u2029", "\ufeff", "\u2003", "\u3000"].each do |space|
      expect(JSON5.parse("1#{space}")).to eq(1)
      expect(JSON5.parse("[1#{space}]")).to eq([1])
      expect(JSON5.parse("{value: 1#{space}}")) .to eq("value" => 1)
    end
  end

  it "converts hexadecimal integers to binary64 without a big integer" do
    random = Random.new(0x5EED)
    500.times do
      digits = Array.new(random.rand(1..80)) { random.rand(16).to_s(16) }.join
      digits = "1#{digits[1..]}" if digits.start_with?("0")
      source = "0x#{digits}"
      expected = Integer(source, 16).to_f
      expect(JSON5.parse(source, number_mode: :float)).to eq(expected), source
      expect(JSON5.parse("-#{source}", number_mode: :float)).to eq(-expected), source
    end

    huge = "0x1" + ("0" * 100_000)
    expect(JSON5.parse(huge, number_mode: :float)).to eq(Float::INFINITY)
  end

  it "rounds hexadecimal binary64 ties to an even significand" do
    expect(JSON5.parse("0x20000000000001", number_mode: :float)).to eq(2.0**53)
    expect(JSON5.parse("0x20000000000003", number_mode: :float)).to eq((2.0**53) + 4)
  end

  it "matches fixed IEEE 754 boundary oracles" do
    expect([Float::MANT_DIG, Float::MAX_EXP]).to eq([53, 1024])
    fixtures = YAML.safe_load(
      File.binread(File.expand_path("fixtures/number_float_oracles.yml", __dir__)),
      permitted_classes: [], permitted_symbols: [], aliases: false
    )
    expect(fixtures.fetch("oracle")).to include("IEEE 754-2019")
    constructors = {
      "largest_finite" => -> { "0x" + "fffffffffffff8" + ("0" * 242) },
      "largest_finite_plus_one" => -> { "0x" + "fffffffffffff8" + ("0" * 241) + "1" },
      "before_overflow_midpoint" => -> { "0x" + "fffffffffffffb" + ("f" * 242) },
      "overflow_midpoint" => -> { "0x" + "fffffffffffffc" + ("0" * 242) }
    }

    fixtures.fetch("cases").each do |fixture|
      source = fixture["source"] || constructors.fetch(fixture.fetch("construction")).call
      value = JSON5.parse(source, number_mode: :float, limits: JSON5::Limits.unbounded)
      bits = [value].pack("G").unpack1("H*")
      expect(bits).to eq(fixture.fetch("expected_bits")), fixture.fetch("id")
    end
  end

  it "converts hexadecimal binary64 values without regular expressions" do
    source = File.read(File.expand_path("../lib/json5/number_value.rb", __dir__))

    expect(source).not_to match(/Regexp|\.match|=~|\/\[/)
    expect(JSON5.parse("0x20000000000003", number_mode: :float)).to eq((2.0**53) + 4)
  end
end
