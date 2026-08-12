# frozen_string_literal: true

RSpec.describe JSON5.const_get(:GeneratedParser, false) do
  class TokenArrayLexer
    def initialize(tokens)
      @tokens = tokens.each_with_index.map do |(kind, value), index|
        raw = kind.is_a?(String) ? kind : kind.to_s
        JSON5::Token.new(kind, value, index, index + 1, 1, index + 1, raw, [])
      end
      offset = @tokens.length
      @tokens << JSON5::Token.new(:EOF, nil, offset, offset, 1, offset + 1, "", [])
    end

    def next_token
      @tokens.shift
    end
  end

  def ecma(value)
    JSON5::ECMAString.new(value.codepoints)
  end

  def parse_tokens(*tokens)
    lexer = TokenArrayLexer.new(tokens)
    builder = JSON5::RubyValueBuilder.new(limits: JSON5::Limits.unbounded)
    described_class.new(lexer, builder).parse_tokens
  end

  it "parses structure from a token stream without the lexer" do
    value = parse_tokens(
      ["{", nil],
      [:IDENTIFIER_NAME, ecma("answer")],
      [":", nil],
      ["[", nil],
      [:NUMBER, JSON5::NumberValue.new("1")],
      [",", nil],
      [:TRUE, ecma("true")],
      [",", nil],
      ["]", nil],
      [",", nil],
      ["}", nil]
    )

    expect(value).to eq("answer" => [1, true])
  end

  it "accepts empty containers and keyword member names" do
    expect(parse_tokens(["[", nil], ["]", nil])).to eq([])
    expect(parse_tokens(["{", nil], [:NULL, ecma("null")], [":", nil], ["{", nil], ["}", nil], ["}", nil]))
      .to eq("null" => {})
  end

  it "rejects malformed token sequences in the grammar" do
    malformed = [
      [["[", nil], [:NUMBER, JSON5::NumberValue.new("1")], [",", nil], [",", nil], ["]", nil]],
      [["{", nil], [:IDENTIFIER_NAME, ecma("a")], [:NUMBER, JSON5::NumberValue.new("1")], ["}", nil]],
      [[:TRUE, ecma("true")], [:FALSE, ecma("false")]]
    ]

    malformed.each do |tokens|
      expect { parse_tokens(*tokens) }.to raise_error(Ibex::Runtime::ParseError)
    end
  end
end
