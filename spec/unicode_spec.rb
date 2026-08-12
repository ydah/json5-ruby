# frozen_string_literal: true

RSpec.describe JSON5::UnicodeTables do
  it "matches the pinned UnicodeData categories for every BMP code point" do
    categories = Hash.new { |hash, key| hash[key] = [] }
    range = nil
    File.foreach(File.expand_path("../tool/unicode/UnicodeData-3.0.0.txt", __dir__)) do |line|
      codepoint, name, category = line.chomp.split(";")
      point = codepoint.to_i(16)
      if name.end_with?(", First>")
        range = [point, category]
      elsif name.end_with?(", Last>")
        start_point, start_category = range
        raise "Unicode range category mismatch" unless start_category == category
        (start_point..point).each { |value| categories[category] << value }
        range = nil
      else
        categories[category] << point
      end
    end

    starts = %w[Lu Ll Lt Lm Lo Nl].flat_map { |category| categories.fetch(category) }
    parts = starts + %w[Mn Mc Nd Pc].flat_map { |category| categories.fetch(category) }
    spaces = categories.fetch("Zs")
    start_set = starts.to_h { |point| [point, true] }
    part_set = parts.to_h { |point| [point, true] }
    space_set = spaces.to_h { |point| [point, true] }
    (0..0xffff).each do |point|
      expect(JSON5::UnicodeTables.identifier_start?(point)).to eq(start_set.key?(point) || [0x24, 0x5f].include?(point))
      expect(JSON5::UnicodeTables.identifier_part?(point)).to eq(
        part_set.key?(point) || [0x24, 0x5f, 0x200c, 0x200d].include?(point)
      )
      expect(JSON5::UnicodeTables.space_separator?(point)).to eq(space_set.key?(point))
    end
  end
end
