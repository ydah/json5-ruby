# frozen_string_literal: true

require "set"
require "digest"
require "json"
require "fileutils"
require "tmpdir"
require "yaml"

module DeterministicJSON5Fuzz
  CONFIG_PATH = File.expand_path("fixtures/conformance/fuzz.yml", __dir__)
  CONFIG = YAML.safe_load(
    File.read(CONFIG_PATH),
    permitted_classes: [],
    permitted_symbols: [],
    aliases: false,
    filename: CONFIG_PATH
  ).freeze

  Node = Struct.new(:source, :expected, :features, keyword_init: true)
  Mutation = Struct.new(:id, :template, :edit, keyword_init: true) do
    def apply
      source = template.dup
      mutated = edit.call(source)
      raise "#{id} did not change its template" if mutated == template

      mutated
    end
  end

  class Generator
    SCALAR_KINDS = %w[null boolean string number].freeze
    STRING_VALUES = ["alpha", "line\nbreak", "A/B", "quote'\"", "café", "line\u2028separator", "paragraph\u2029separator"].freeze
    COMMENT_FORMS = %i[block line].freeze

    def initialize(seed:, max_depth:, max_width:, feature_weights:, feature_rates:)
      @random = Random.new(seed)
      @max_depth = Integer(max_depth)
      @max_width = Integer(max_width)
      @weights = feature_weights.transform_keys(&:to_s).freeze
      @rates = feature_rates.transform_keys(&:to_s).freeze

      raise ArgumentError, "max_depth must be non-negative" if @max_depth.negative?
      raise ArgumentError, "max_width must be non-negative" if @max_width.negative?
      @weights.each_value { |weight| raise ArgumentError, "weights must be positive" unless weight.is_a?(Integer) && weight.positive? }
      @rates.each_value { |rate| raise ArgumentError, "rates must be between zero and one" unless rate.is_a?(Numeric) && rate.between?(0, 1) }
    end

    def generate
      node = value(0)
      prefix, prefix_features = trivia
      suffix, suffix_features = trivia
      Node.new(
        source: "#{prefix}#{node.source}#{suffix}",
        expected: node.expected,
        features: node.features | prefix_features | suffix_features
      )
    end

    private

    def value(depth)
      kinds = depth >= @max_depth ? SCALAR_KINDS : @weights.keys
      case weighted_pick(kinds)
      when "null"
        Node.new(source: "null", expected: nil, features: Set[:keyword_literal])
      when "boolean"
        boolean = @random.rand(2).zero?
        Node.new(source: boolean.to_s, expected: boolean, features: Set[:keyword_literal])
      when "string"
        string_node
      when "number"
        number_node
      when "array"
        array_node(depth)
      when "object"
        object_node(depth)
      else
        raise "unknown generated value kind"
      end
    end

    def weighted_pick(kinds)
      total = kinds.sum { |kind| @weights.fetch(kind) }
      choice = @random.rand(total)
      kinds.each do |kind|
        weight = @weights.fetch(kind)
        return kind if choice < weight

        choice -= weight
      end
      raise "weighted choice exhausted"
    end

    def array_node(depth)
      elements = Array.new(@random.rand(0..@max_width)) { value(depth + 1) }
      features = elements.each_with_object(Set[:array]) { |element, set| set.merge(element.features) }
      source = +"["
      opening, opening_features = trivia
      source << opening
      features.merge(opening_features)

      elements.each_with_index do |element, index|
        source << element.source
        next if index == elements.length - 1

        before, before_features = trivia
        after, after_features = trivia
        source << before << "," << after
        features.merge(before_features).merge(after_features)
      end

      if !elements.empty? && chance?("trailing_comma")
        before, before_features = trivia
        source << before << ","
        features << :trailing_comma
        features.merge(before_features)
      end

      closing, closing_features = trivia
      source << closing << "]"
      features.merge(closing_features)
      Node.new(source: source, expected: elements.map(&:expected), features: features)
    end

    def object_node(depth)
      members = Array.new(@random.rand(0..@max_width)) do |index|
        key = identifier(index, depth)
        key_node = member_name_node(key)
        [key, key_node, value(depth + 1)]
      end
      features = Set[:object]
      source = +"{"
      opening, opening_features = trivia
      source << opening
      features.merge(opening_features)

      members.each_with_index do |(key, key_node, member_value), index|
        before_colon, before_colon_features = trivia
        after_colon, after_colon_features = trivia
        source << key_node.source << before_colon << ":" << after_colon << member_value.source
        features.merge(key_node.features).merge(member_value.features)
        features.merge(before_colon_features).merge(after_colon_features)
        next if index == members.length - 1

        before_comma, before_comma_features = trivia
        after_comma, after_comma_features = trivia
        source << before_comma << "," << after_comma
        features.merge(before_comma_features).merge(after_comma_features)
      end

      if !members.empty? && chance?("trailing_comma")
        before, before_features = trivia
        source << before << ","
        features << :trailing_comma
        features.merge(before_features)
      end

      closing, closing_features = trivia
      source << closing << "}"
      features.merge(closing_features)
      expected = members.to_h { |key, _key_node, member_value| [key, member_value.expected] }
      Node.new(source: source, expected: expected, features: features)
    end

    def identifier(index, depth)
      suffix = "#{depth}_#{index}_#{@random.rand(10_000)}"
      chance?("unicode_identifier") ? "café_#{suffix}" : "key_#{suffix}"
    end

    def member_name_node(key)
      if @random.rand(2).zero?
        features = Set[:unquoted_identifier]
        features << :unicode_identifier unless key.ascii_only?
        Node.new(source: key, expected: key, features: features)
      else
        node = string_node(key)
        node.features << :quoted_member_name
        node
      end
    end

    def string_node(value = STRING_VALUES.sample(random: @random))
      delimiter = @random.rand(2).zero? ? "'" : '"'
      features = Set[delimiter == "'" ? :single_quote : :double_quote]
      encoded_parts = value.each_codepoint.map do |codepoint|
        character = codepoint.chr(Encoding::UTF_8)
        if character == delimiter || character == "\\"
          features << :escape
          "\\#{character}"
        elsif character == "\n"
          features << :named_escape
          "\\n"
        elsif codepoint == 0x2028
          features << :unescaped_line_separator
          character
        elsif codepoint == 0x2029
          features << :unescaped_paragraph_separator
          character
        elsif codepoint < 0x80 && chance?("escape")
          features << :escape
          if @random.rand(3).zero?
            features << :hex_escape
            format("\\x%02X", codepoint)
          elsif !character.match?(/[0-9]/) && !"bfnrtv0xu".include?(character)
            features << :non_special_escape
            "\\#{character}"
          else
            features << :unicode_escape
            format("\\u%04X", codepoint)
          end
        else
          character
        end
      end
      if encoded_parts.length > 1 && chance?("escape") && @random.rand(3).zero?
        encoded_parts.insert(@random.rand(1...encoded_parts.length), "\\\n")
        features << :line_continuation
      end
      encoded = encoded_parts.join
      Node.new(source: "#{delimiter}#{encoded}#{delimiter}", expected: value, features: features)
    end

    def number_node
      case @random.rand(8)
      when 0
        integer = @random.rand(-500..500)
        Node.new(source: integer.to_s, expected: integer, features: Set[:decimal])
      when 1
        digit = @random.rand(1..9)
        source = ".#{digit}"
        Node.new(source: source, expected: Rational(digit, 10).to_f, features: Set[:decimal, :leading_dot])
      when 2
        integer = @random.rand(1..500)
        source = "#{integer}."
        Node.new(source: source, expected: integer.to_f, features: Set[:decimal, :trailing_dot])
      when 3
        mantissa = @random.rand(1..20)
        exponent = @random.rand(0..8)
        sign = @random.rand(2).zero? ? "+" : "-"
        source = "#{mantissa}e#{sign}#{exponent}"
        signed_exponent = sign == "-" ? -exponent : exponent
        expected = (mantissa * (Rational(10)**signed_exponent)).to_f
        Node.new(source: source, expected: expected, features: Set[:decimal, :exponent])
      when 4
        integer = @random.rand(1..0xffff)
        sign = @random.rand(2).zero? ? "" : "-"
        source = "#{sign}0x#{integer.to_s(16)}"
        Node.new(source: source, expected: sign.empty? ? integer : -integer, features: Set[:hex])
      when 5
        sign = ["", "+", "-"].sample(random: @random)
        expected = sign == "-" ? -Float::INFINITY : Float::INFINITY
        Node.new(source: "#{sign}Infinity", expected: expected, features: Set[:infinity])
      when 6
        sign = ["", "+", "-"].sample(random: @random)
        Node.new(source: "#{sign}NaN", expected: Float::NAN, features: Set[:nan])
      when 7
        Node.new(source: "-0", expected: -0.0, features: Set[:decimal, :negative_zero])
      end
    end

    def trivia
      return [@random.rand(2).zero? ? "" : " ", Set.new] unless chance?("comment")

      case COMMENT_FORMS.sample(random: @random)
      when :block
        ["/*f#{@random.rand(10_000)}*/", Set[:comment, :block_comment]]
      when :line
        ["// f#{@random.rand(10_000)}\n", Set[:comment, :line_comment]]
      end
    end

    def chance?(name)
      @random.rand < @rates.fetch(name)
    end
  end

  INVALID_MUTATIONS = [
    Mutation.new(id: "delimiter_removal", template: "[1, 2]", edit: ->(source) { source.delete_suffix("]") }),
    Mutation.new(id: "colon_removal", template: "{key: 1}", edit: ->(source) { source.sub(":", "") }),
    Mutation.new(id: "double_comma", template: "[1, 2]", edit: ->(source) { source.sub(",", ",,") }),
    Mutation.new(id: "malformed_escape", template: '"\\x41"', edit: ->(source) { source.sub("41", "G1") }),
    Mutation.new(id: "malformed_exponent", template: "1e2", edit: ->(source) { source.delete_suffix("2") }),
    Mutation.new(id: "leading_zero", template: "1", edit: ->(source) { source.insert(0, "0") }),
    Mutation.new(id: "comment_inside_number", template: "+1", edit: ->(source) { source.insert(1, "/*gap*/") }),
    Mutation.new(id: "keyword_suffix", template: "true", edit: ->(source) { source << "x" }),
    Mutation.new(
      id: "invalid_utf8",
      template: '"ok"',
      edit: lambda do |source|
        source.force_encoding(Encoding::UTF_8)
        source.setbyte(1, 0xff)
        source
      end
    )
  ].freeze

  METAMORPHIC_SEED = 0x51A7E
  METAMORPHIC_ITERATIONS = 100

  def self.each_generated(config = CONFIG)
    config.fetch("seeds").each do |seed|
      generator = Generator.new(
        seed: seed,
        max_depth: config.fetch("max_depth"),
        max_width: config.fetch("max_width"),
        feature_weights: config.fetch("feature_weights"),
        feature_rates: config.fetch("feature_rates")
      )
      config.fetch("iterations_per_seed").times do |iteration|
        yield seed, iteration, generator.generate
      end
    end
  end

  def self.each_metamorphic
    random = Random.new(METAMORPHIC_SEED)
    METAMORPHIC_ITERATIONS.times do |iteration|
      key = "key#{iteration}"
      value = Array.new(4) { (0x41 + random.rand(26)).chr }.join
      escaped_key = "\\u006B#{key.delete_prefix('k')}"
      hex_value = value.bytes.map { |byte| format("\\x%02X", byte) }.join
      unicode_value = value.bytes.map { |byte| format("\\u%04X", byte) }.join
      expected = { key => value }
      variants = [
        "{#{key}: '#{value}'}",
        "/* before */ { '#{key}' /* colon */ : \"#{value}\", } // after",
        "{#{escaped_key}: '#{hex_value}'}",
        "{\"#{key}\": \"#{unicode_value}\"}"
      ]
      variants.each_with_index { |source, variant| yield iteration, variant, source, expected }
    end
  end

  def self.each_invalid_mutation
    INVALID_MUTATIONS.each { |mutation| yield mutation, mutation.apply }
  end

  def self.corpus_sha256
    digest = Digest::SHA256.new
    record = lambda do |category, source|
      label = category.to_s.b
      bytes = source.b
      digest << [label.bytesize].pack("Q>") << label
      digest << [bytes.bytesize].pack("Q>") << bytes
    end
    each_generated { |seed, iteration, generated| record.call("valid/#{seed}/#{iteration}", generated.source) }
    each_metamorphic do |iteration, variant, source, _expected|
      record.call("metamorphic/#{iteration}/#{variant}", source)
    end
    each_invalid_mutation do |mutation, mutated|
      record.call("mutation/#{mutation.id}/template", mutation.template)
      record.call("mutation/#{mutation.id}/mutated", mutated)
    end
    digest.hexdigest
  end

  def self.with_failure_artifact(payload)
    yield
  rescue RSpec::Expectations::ExpectationNotMetError, StandardError => error
    path = ENV["JSON5_FUZZ_FAILURE_PATH"]
    if path && !path.empty?
      FileUtils.mkdir_p(File.dirname(File.expand_path(path)))
      File.write(path, JSON.pretty_generate(payload.merge(
        "error_class" => error.class.name,
        "error_message" => error.message
      )) + "\n")
    end
    raise
  end
end

RSpec.describe "deterministic JSON5 grammar fuzzing" do
  REQUIRED_FEATURES = %i[
    array object comment block_comment line_comment unquoted_identifier unicode_identifier
    quoted_member_name single_quote double_quote hex_escape unicode_escape trailing_comma
    leading_dot trailing_dot exponent hex infinity nan negative_zero line_continuation
    unescaped_line_separator unescaped_paragraph_separator non_special_escape
  ].freeze

  before(:all) do
    path = ENV["JSON5_FUZZ_FAILURE_PATH"]
    File.delete(path) if path && File.file?(path)
  end

  def expect_equivalent(actual, expected, context)
    if expected.is_a?(Float) && expected.nan?
      expect(actual).to be_a(Float), context
      expect(actual).to be_nan, context
    elsif expected.is_a?(Float) && expected.zero? && (1.0 / expected).negative?
      expect(actual).to be_a(Float), context
      expect(actual).to be_zero, context
      expect(1.0 / actual).to eq(-Float::INFINITY), context
    elsif expected.is_a?(Array)
      expect(actual).to be_an(Array), context
      expect(actual.length).to eq(expected.length), context
      actual.zip(expected).each_with_index do |(actual_item, expected_item), index|
        expect_equivalent(actual_item, expected_item, "#{context}\npath=$[#{index}]")
      end
    elsif expected.is_a?(Hash)
      expect(actual).to be_a(Hash), context
      expect(actual.keys).to contain_exactly(*expected.keys), context
      expected.each do |key, expected_value|
        expect_equivalent(actual.fetch(key), expected_value, "#{context}\npath=$.#{key}")
      end
    else
      expect(actual).to eq(expected), context
    end
  end

  it "parses reproducible JSON5-feature-rich values" do
    config = DeterministicJSON5Fuzz::CONFIG
    observed_features = Set.new

    DeterministicJSON5Fuzz.each_generated(config) do |seed, iteration, generated|
      context = "seed=#{seed} iteration=#{iteration}\nsource=#{generated.source.dump}"
      DeterministicJSON5Fuzz.with_failure_artifact(
        "category" => "valid",
        "seed" => seed,
        "iteration" => iteration,
        "source" => generated.source
      ) do
        actual = begin
          JSON5.parse(generated.source, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
        rescue StandardError => error
          raise RSpec::Expectations::ExpectationNotMetError,
            "valid generator output failed: #{context}\n#{error.class}: #{error.message}"
        end

        expect_equivalent(actual, generated.expected, context)
      end
      observed_features.merge(generated.features)
    end

    missing = REQUIRED_FEATURES - observed_features.to_a
    expect(missing).to be_empty, "configured seeds did not cover features: #{missing.join(", ")}"
  end

  it "preserves values across syntax-equivalent JSON5 renderings" do
    DeterministicJSON5Fuzz.each_metamorphic do |iteration, variant, source, expected|
      DeterministicJSON5Fuzz.with_failure_artifact(
        "category" => "metamorphic",
        "iteration" => iteration,
        "variant" => variant,
        "source" => source
      ) do
        expect(JSON5.parse(source, diagnostics: :ignore, limits: JSON5::Limits.unbounded))
          .to eq(expected), "iteration=#{iteration} source=#{source.dump}"
      end
    end
  end

  it "rejects every single-edit invalid mutation" do
    configured_ids = DeterministicJSON5Fuzz::CONFIG.fetch("invalid_mutations")
    actual_ids = DeterministicJSON5Fuzz::INVALID_MUTATIONS.map(&:id)
    expect(actual_ids).to eq(configured_ids)

    DeterministicJSON5Fuzz.each_invalid_mutation do |mutation, mutated|
      context = "mutation=#{mutation.id} template=#{mutation.template.dump}"
      DeterministicJSON5Fuzz.with_failure_artifact(
        "category" => "invalid_mutation",
        "mutation" => mutation.id,
        "template" => mutation.template,
        "source_bytes" => mutated.bytes
      ) do
        expect do
          JSON5.parse(mutation.template, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
        end.not_to raise_error, context
        expect do
          JSON5.parse(mutated, diagnostics: :ignore, limits: JSON5::Limits.unbounded)
        end.to raise_error(JSON5::Error), "#{context} source=#{mutated.dump}"
      end
    end
  end

  it "binds every generated and mutated source to the corpus digest" do
    expect(DeterministicJSON5Fuzz.corpus_sha256)
      .to eq(DeterministicJSON5Fuzz::CONFIG.fetch("corpus_sha256"))

    Dir.mktmpdir("json5-fuzz-artifact-") do |directory|
      artifact = File.join(directory, "failure.json")
      previous = ENV["JSON5_FUZZ_FAILURE_PATH"]
      begin
        ENV["JSON5_FUZZ_FAILURE_PATH"] = artifact
        expect do
          DeterministicJSON5Fuzz.with_failure_artifact("category" => "expectation-probe") do
            expect(:actual).to eq(:expected)
          end
        end.to raise_error(RSpec::Expectations::ExpectationNotMetError)
      ensure
        ENV["JSON5_FUZZ_FAILURE_PATH"] = previous
      end

      failure = JSON.parse(File.read(artifact))
      expect(failure.fetch("category")).to eq("expectation-probe")
      expect(failure.fetch("error_class")).to eq("RSpec::Expectations::ExpectationNotMetError")
    end
  end
end
