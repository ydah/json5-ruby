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
      freeze: false,
      preserve_trivia: true,
      borrow_source: false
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
      source = source.dup.force_encoding(Encoding::UTF_8) if source.encoding == Encoding::ASCII_8BIT
      parse(source, **options)
    end

    def self.parse_document(source, **options)
      unknown_options = options.keys - DEFAULT_OPTIONS.keys
      unless unknown_options.empty?
        raise ArgumentError, "unknown options: #{unknown_options.map(&:to_s).sort.join(', ')}"
      end
      merged = DEFAULT_OPTIONS.merge(options)
      unless source.is_a?(String)
        raise TypeError, "source must be a String"
      end
      owned_source = merged.fetch(:borrow_source) ? source : source.dup.freeze
      collected_diagnostics = []
      diagnostics = merged.fetch(:diagnostics)
      diagnostic_target = case diagnostics
      when Array
        collected_diagnostics = diagnostics
        diagnostics
      when :ignore
        :ignore
      else
        if diagnostics.respond_to?(:call)
          ->(diagnostic) { collected_diagnostics << diagnostic; diagnostics.call(diagnostic) }
        else
          collected_diagnostics
        end
      end
      DocumentParser.new(
        owned_source,
        limits: merged.fetch(:limits),
        diagnostics: diagnostic_target,
        filename: merged.fetch(:filename),
        preserve_trivia: merged.fetch(:preserve_trivia),
        collected_diagnostics: collected_diagnostics
      ).parse
    end

    def self.read_source(io, limits)
      return io.read unless limits.max_input_bytes
      source = String.new
      chunk_size = [limits.max_input_bytes + 1, 16 * 1024].min
      while source.bytesize <= limits.max_input_bytes
        chunk = io.read(chunk_size)
        break if chunk.nil? || chunk.empty?
        source << chunk
        next unless source.bytesize > limits.max_input_bytes

        raise LimitError.new(
          "input exceeds max_input_bytes",
          code: "maximum_input_size_exceeded",
          byte_offset: limits.max_input_bytes,
          end_byte_offset: source.bytesize,
          excerpt: source.byteslice([limits.max_input_bytes - 40, 0].max...source.bytesize + 40)&.scrub
        )
      end
      source
    end

    def initialize(source, **options)
      unknown_options = options.keys - DEFAULT_OPTIONS.keys
      unless unknown_options.empty?
        raise ArgumentError, "unknown options: #{unknown_options.map(&:to_s).sort.join(', ')}"
      end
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
        freeze_values: @options.fetch(:freeze),
        source: @input.source,
        filename: @options.fetch(:filename)
      )
      lexer = Lexer.new(
        @input,
        limits: @options.fetch(:limits),
        diagnostics: @options.fetch(:diagnostics),
        filename: @options.fetch(:filename)
      )
      @lexer = lexer
      generated = GeneratedParser.new(lexer, builder)
      generated.parse_tokens
    rescue JSON5::Error => error
      raise enrich_error(error)
    rescue Ibex::Runtime::ParseError => error
      raise enrich_error(translate_parse_error(error))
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
      token = @lexer&.last_token
      message = "unexpected #{unexpected || 'token'}"
      message += "; expected #{expected.join(', ')}" if expected && !expected.empty?
      ParseError.new(
        message,
        code: "unexpected_token",
        filename: @options.fetch(:filename),
        byte_offset: token&.start_byte || @input.index,
        end_byte_offset: token&.end_byte || @input.index,
        line: token&.line || @input.line,
        column: token&.column || @input.column,
        unexpected: unexpected,
        expected: expected
      )
    end

    def enrich_error(error)
      return error if error.byte_offset && error.end_byte_offset && error.line && error.column && error.excerpt

      token = @lexer&.last_token
      offset = error.byte_offset || token&.start_byte || @input.index
      finish = error.end_byte_offset || token&.end_byte || @input.index
      error.with_context(
        filename: error.filename || @options.fetch(:filename),
        byte_offset: offset,
        end_byte_offset: finish,
        line: error.line || token&.line || @input.line,
        column: error.column || token&.column || @input.column,
        excerpt: error.excerpt || @input.excerpt_at(offset)
      )
    end
  end
end
