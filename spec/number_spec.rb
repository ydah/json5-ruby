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
    %w[01 1a 0x 1e +/*x*/1].each do |source|
      expect { first_token(source) }.to raise_error(JSON5::Error)
    end
  end
end
