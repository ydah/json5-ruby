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
end

RSpec.describe JSON5::Limits do
  it "is immutable and has an unbounded form" do
    expect { described_class.default.max_depth = 1 }.to raise_error(NoMethodError)
    expect(described_class.unbounded.max_depth).to be_nil
  end
end
