# frozen_string_literal: true

RSpec.describe "deterministic JSON5 grammar fuzzing" do
  def generated_value(random, depth = 0)
    return [nil, true, false, random.rand(-100..100), "s#{random.rand(1000)}"].sample(random: random) if depth >= 3

    case random.rand(5)
    when 0 then nil
    when 1 then random.rand(2).zero?
    when 2 then random.rand(-100..100)
    when 3 then "s#{random.rand(1000)}"
    when 4
      if random.rand(2).zero?
        Array.new(random.rand(4)) { generated_value(random, depth + 1) }
      else
        Array.new(random.rand(4)).to_h { ["k#{random.rand(8)}", generated_value(random, depth + 1)] }
      end
    end
  end

  it "round-trips generated strict JSON values" do
    random = Random.new(12_648_430)
    100.times do
      expected = generated_value(random)
      source = JSON.generate(expected)
      expect(JSON5.parse(source)).to eq(expected), source
    end
  end
end
