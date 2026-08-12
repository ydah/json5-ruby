# frozen_string_literal: true

module JSON5
  class Parser
    DEFAULT_OPTIONS = {
      duplicate_keys: :last,
      number_mode: :native,
      string_mode: :ruby,
      lone_surrogate: :error,
      diagnostics: nil,
      limits: Limits.default,
      filename: nil,
      freeze: false
    }.freeze

    def self.parse(source, **options)
      new(source, **options).parse
    end

    def self.load(io, **options)
      unless io.respond_to?(:read)
        raise TypeError, "io must respond to #read"
      end
      limits = options.fetch(:limits, Limits.default)
      source = read_source(io, limits)
      parse(source, **options)
    end

    def self.read_source(io, limits)
      return io.read unless limits.max_input_bytes
      source = String.new
      chunk_size = [limits.max_input_bytes + 1, 16 * 1024].min
      while source.bytesize <= limits.max_input_bytes
        chunk = io.read(chunk_size)
        break if chunk.nil? || chunk.empty?
        source << chunk
      end
      source
    end

    def initialize(source, **options)
      @options = DEFAULT_OPTIONS.merge(options)
      validate_options
      @input = Input.new(source, limits: @options.fetch(:limits))
    end

    def parse
      builder = RubyValueBuilder.new(
        number_mode: @options.fetch(:number_mode),
        string_mode: @options.fetch(:string_mode),
        lone_surrogate: @options.fetch(:lone_surrogate),
        duplicate_keys: @options.fetch(:duplicate_keys),
        limits: @options.fetch(:limits),
        diagnostics: @options.fetch(:diagnostics),
        freeze_values: @options.fetch(:freeze)
      )
      lexer = Lexer.new(
        @input,
        limits: @options.fetch(:limits),
        diagnostics: @options.fetch(:diagnostics),
        filename: @options.fetch(:filename)
      )
      generated = GeneratedParser.new(lexer, builder)
      generated.parse_tokens
    rescue JSON5::Error
      raise
    rescue StandardError => error
      raise translate_parse_error(error)
    end

    private

    def validate_options
      limits = @options.fetch(:limits)
      unless limits.is_a?(Limits)
        raise ArgumentError, "limits must be a JSON5::Limits"
      end
      unless @options.fetch(:diagnostics).nil? || @options.fetch(:diagnostics) == :ignore ||
        @options.fetch(:diagnostics).is_a?(Array) || @options.fetch(:diagnostics).respond_to?(:call)
        raise ArgumentError, "diagnostics must be an Array, callable, :ignore, or nil"
      end
    end

    def translate_parse_error(error)
      expected = error.respond_to?(:expected_tokens) ? error.expected_tokens : nil
      unexpected = error.respond_to?(:token_name) ? error.token_name : nil
      ParseError.new(
        error.message,
        code: "unexpected_token",
        filename: @options.fetch(:filename),
        byte_offset: @input.index,
        end_byte_offset: @input.index,
        line: @input.line,
        column: @input.column,
        unexpected: unexpected,
        expected: expected
      )
    end
  end
end
