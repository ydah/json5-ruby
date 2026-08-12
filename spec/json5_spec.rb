# frozen_string_literal: true

RSpec.describe JSON5 do
  it "has a version number" do
    expect(JSON5::VERSION).to eq("0.1.0")
  end

  it "keeps the original namespace as a compatibility alias" do
    expect(Json5).to equal(JSON5)
  end

  it "has no runtime gem dependencies" do
    specification = Gem::Specification.load(File.expand_path("../json5.gemspec", __dir__))
    expect(specification.runtime_dependencies).to be_empty
  end
end
