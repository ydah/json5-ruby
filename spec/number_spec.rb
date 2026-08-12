# frozen_string_literal: true

RSpec.describe "JSON5 number lexing" do
  def first_token(source)
    JSON5::Lexer.new(JSON5::Input.new(source), diagnostics: :ignore).next_token
  end

  it "keeps signed special numbers in one token" do
    expect(first_token("-Infinity").value).to eq("-Infinity")
    expect(first_token("+NaN").value).to eq("+NaN")
  end

  it "accepts JSON5 decimal and hexadecimal forms" do
    expect(%w[0 1 1. 0.5 .5 1.e2 0x2A -0].map { |source| first_token(source).value }).to eq(%w[0 1 1. 0.5 .5 1.e2 0x2A -0])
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
end
