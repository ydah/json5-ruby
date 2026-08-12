# frozen_string_literal: true

RSpec.describe "JSON5.parse" do
  it "parses the complete JSON5 value grammar" do
    source = <<~JSON5
      {
        unquoted: 'value',
        quoted: "line\\n",
        numbers: [0, .5, 1., 0x2a, -Infinity, NaN,],
        nested: {true: false, null: null,},
      }
    JSON5
    value = JSON5.parse(source)
    expect(value["unquoted"]).to eq("value")
    expect(value["quoted"]).to eq("line\n")
    expect(value["numbers"][3]).to eq(42)
    expect(value["numbers"][4]).to eq(-Float::INFINITY)
    expect(value["nested"]).to eq("true" => false, "null" => nil)
  end

  it "accepts comments and BOM anywhere trivia is allowed" do
    expect(JSON5.parse("\uFEFF/*before*/ [1, // after\n 2,] /*end*/")).to eq([1, 2])
  end

  it "rejects a second top-level value" do
    expect { JSON5.parse("true false") }.to raise_error(JSON5::ParseError) { |error|
      expect(error.code).to eq("unexpected_token")
      expect(error.expected).not_to be_empty
    }
  end

  it "exposes valid? as a parser wrapper" do
    expect(JSON5.valid?("{a: 1}")).to be(true)
    expect(JSON5.valid?("{a:}")).to be(false)
  end
end
