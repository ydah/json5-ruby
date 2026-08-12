# frozen_string_literal: true

RSpec.describe "strict JSON differential behavior" do
  it "matches Ruby JSON for the strict JSON subset" do
    sources = [
      '{"a":[1,true,false,null,"text"]}',
      '{"nested":{"x":2.5,"y":-3e2}}',
      '[0,1,2,3.25,10e-2]'
    ]
    sources.each do |source|
      expect(JSON5.parse(source)).to eq(JSON.parse(source))
    end
  end

  it "is stable under token trivia insertion" do
    compact = '{a:[1,2,{b:"x"}]}'
    spaced = " /* leading */ { a : [ 1 , // first\n 2 , { b : \"x\" } ] } /* trailing */ "
    expect(JSON5.parse(spaced)).to eq(JSON5.parse(compact))
  end
end
