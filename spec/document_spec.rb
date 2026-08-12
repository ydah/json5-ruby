# frozen_string_literal: true

RSpec.describe JSON5::Document do
  it "keeps source spans, raw lexemes, and trivia" do
    source = " /* leading */ {a: 0x2a, b: 'x',} // trailing\n"
    document = JSON5.parse_document(source)
    expect(document.source).to eq(source)
    expect(document.root.type).to eq(:object)
    expect(document.root.raw).to eq("{a: 0x2a, b: 'x',}")
    expect(document.root.members.map { |member| member.name.type }).to eq(%i[identifier_name identifier_name])
    expect(document.root.members.first.value.raw).to eq("0x2a")
    expect(document.root.members.last.value.quote).to eq(0x27)
    expect(document.root.members.first.name.leading_trivia).to be_empty
    expect(document.trailing_trivia.map(&:kind)).to include(:line_comment)
  end

  it "owns its source by default" do
    source = String.new("{a: 1}")
    document = JSON5.parse_document(source)
    source.replace("{b: 2}")
    expect(document.raw).to eq("{a: 1}")
  end

  it "retains duplicate members" do
    document = JSON5.parse_document("{a: 1, a: 2}")
    expect(document.root.members.map { |member| member.value.raw }).to eq(%w[1 2])
  end
end
