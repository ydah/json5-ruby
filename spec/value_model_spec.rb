# frozen_string_literal: true

RSpec.describe JSON5::ECMAString do
  it "preserves UTF-16 code units and combines valid pairs" do
    value = described_class.new([0xd83d, 0xde00])
    expect(value.code_units).to eq([0xd83d, 0xde00])
    expect(value.to_utf8).to eq("😀")
  end

  it "requires an explicit policy for lone surrogates" do
    value = described_class.new([0xd800])
    expect { value.to_utf8 }.to raise_error(JSON5::ConversionError)
    expect(value.to_utf8(lone_surrogate: :replace)).to eq("�")
  end

  it "distinguishes valid surrogate pairs from unpaired surrogates" do
    expect(described_class.new([0xd83d, 0xde00]).lone_surrogate?).to be(false)
    expect(described_class.new([0xd800]).lone_surrogate?).to be(true)
    expect(described_class.new([0xdc00]).lone_surrogate?).to be(true)
    expect(described_class.new([0xd800, 0xd83d, 0xde00]).lone_surrogate?).to be(true)
  end
end

RSpec.describe "JSON5 string conversion" do
  it "warns only when replacement actually consumes an unpaired surrogate" do
    paired_diagnostics = []
    paired = JSON5.parse(
      "'\\uD83D\\uDE00'",
      lone_surrogate: :replace,
      diagnostics: paired_diagnostics
    )

    lone_diagnostics = []
    lone = JSON5.parse(
      "'a\\uD800b'",
      lone_surrogate: :replace,
      diagnostics: lone_diagnostics
    )

    expect(paired).to eq("😀")
    expect(paired_diagnostics).to be_empty
    expect(lone).to eq("a�b")
    expect(lone_diagnostics.map(&:code)).to eq(["lone_surrogate_replaced"])
    expect { JSON5.parse("'\\uD800'") }.to raise_error(JSON5::ConversionError)
    expect(JSON5.parse("'\\uD800'", string_mode: :code_units).code_units).to eq([0xd800])
  end

  it "keeps value strings mutable by default and freezes hash keys" do
    value = JSON5.parse("{name: 'value', nested: ['item'], true: 'literal'}")

    expect(value.values_at("name", "true")).to all(satisfy { |item| !item.frozen? })
    expect(value["nested"].first).not_to be_frozen
    expect(value.keys).to all(be_frozen)

    value["name"] << "!"
    value["nested"].first << "!"
    expect(value["name"]).to eq("value!")
    expect(value["nested"]).to eq(["item!"])
  end

  it "deeply freezes values when requested" do
    value = JSON5.parse("{root: ['value', {leaf: 'text'}]}", freeze: true)

    expect(value).to be_frozen
    expect(value.keys).to all(be_frozen)
    expect(value["root"]).to be_frozen
    expect(value["root"].first).to be_frozen
    expect(value["root"].last).to be_frozen
    expect(value["root"].last.keys).to all(be_frozen)
    expect(value["root"].last["leaf"]).to be_frozen
  end
end

RSpec.describe JSON5::Limits do
  it "is immutable and has an unbounded form" do
    expect { described_class.default.max_depth = 1 }.to raise_error(NoMethodError)
    expect(described_class.unbounded.max_depth).to be_nil
  end
end
