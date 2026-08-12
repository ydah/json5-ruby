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
      warn_duplicate_keys: false,
      preserve_trivia: true,
      borrow_source: false
    }.freeze
    PARSE_OPTION_KEYS = (DEFAULT_OPTIONS.keys - %i[preserve_trivia borrow_source]).freeze
    DOCUMENT_OPTION_KEYS = %i[diagnostics limits filename preserve_trivia borrow_source].freeze

    def self.parse(source, **options)
      new(source, **options).parse
    end

    def self.load(io, **options)
      unless io.respond_to?(:read)
        raise TypeError, "io must respond to #read"
      end
      validate_option_keys!(options, PARSE_OPTION_KEYS)
      validate_parse_options!(options)
      limits = options.fetch(:limits, Limits.default)
      source = read_source(io, limits, filename: options.fetch(:filename, nil))
      parse(source, **options)
    end

    def self.parse_document(source, **options)
      validate_option_keys!(options, DOCUMENT_OPTION_KEYS)
      merged = DEFAULT_OPTIONS.merge(options)
      validate_limits_option!(merged.fetch(:limits))
      validate_diagnostics_option!(merged.fetch(:diagnostics))
      validate_boolean_option!(merged.fetch(:preserve_trivia), :preserve_trivia)
      validate_boolean_option!(merged.fetch(:borrow_source), :borrow_source)
      unless source.is_a?(String)
        raise TypeError, "source must be a String"
      end
      if merged[:limits].max_input_bytes && source.bytesize > merged[:limits].max_input_bytes
        Input.new(source, limits: merged.fetch(:limits), filename: merged.fetch(:filename))
      end
      owned_source = merged.fetch(:borrow_source) ? source : source.dup.freeze
      collected_diagnostics = []
      diagnostics = merged.fetch(:diagnostics)
      diagnostic_target = case diagnostics
      when Array
        ->(diagnostic) { collected_diagnostics << diagnostic; diagnostics << diagnostic }
      when :ignore
        :ignore
      else
        if diagnostics.respond_to?(:call)
          ->(diagnostic) { collected_diagnostics << diagnostic; diagnostics.call(diagnostic) }
        else
          lambda do |diagnostic|
            collected_diagnostics << diagnostic
            DiagnosticSink.write_default_warning(diagnostic)
          end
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

    def self.read_source(io, limits, filename: nil)
      external_encoding = io.external_encoding if io.respond_to?(:external_encoding)
      external_encoding = nil unless [Encoding::UTF_8, Encoding::US_ASCII].include?(external_encoding)
      allow_binary_chunks = !external_encoding.nil?
      unless limits.max_input_bytes
        source = io.read
        validate_read_chunk!(source, filename: filename, byte_offset: 0, preceding: nil,
                             allow_binary: allow_binary_chunks)
        return normalize_read_encoding(source, external_encoding)
      end

      source = String.new(encoding: Encoding::BINARY)
      source_encoding = external_encoding
      chunk_size = [limits.max_input_bytes + 1, 16 * 1024].min
      while source.bytesize <= limits.max_input_bytes
        chunk = io.read(chunk_size)
        break if chunk.nil?
        validate_read_chunk!(chunk, filename: filename, byte_offset: source.bytesize, preceding: source,
                             allow_binary: allow_binary_chunks)
        break if chunk.empty?
        source_encoding = merged_read_encoding(source_encoding, chunk.encoding)
        remaining = limits.max_input_bytes + 1 - source.bytesize
        if chunk.bytesize >= remaining
          position_bytes = source + chunk.b.byteslice(0, remaining + 3).to_s
          position_bytes.force_encoding(source_encoding || Encoding::UTF_8)
          line, column = Input.position_for(position_bytes, limits.max_input_bytes)
          raise LimitError.new(
            "input exceeds max_input_bytes",
            code: "maximum_input_size_exceeded",
            filename: filename,
            byte_offset: limits.max_input_bytes,
            end_byte_offset: limits.max_input_bytes + 1,
            line: line,
            column: column,
            excerpt: limit_excerpt(source, chunk, limits.max_input_bytes)
          )
        end
        source << chunk.b
      end
      source.force_encoding(source_encoding || Encoding::UTF_8)
    end

    def self.normalize_read_encoding(source, external_encoding)
      return source unless source.encoding == Encoding::ASCII_8BIT && external_encoding

      source.dup.force_encoding(external_encoding)
    end

    def self.merged_read_encoding(current, chunk_encoding)
      return current if chunk_encoding == Encoding::ASCII_8BIT
      return Encoding::UTF_8 if current == Encoding::UTF_8 || chunk_encoding == Encoding::UTF_8

      current || chunk_encoding
    end

    def self.validate_read_chunk!(chunk, filename:, byte_offset:, preceding:, allow_binary: false)
      raise TypeError, "io#read must return a String" unless chunk.is_a?(String)
      return if [Encoding::UTF_8, Encoding::US_ASCII].include?(chunk.encoding) ||
        (allow_binary && chunk.encoding == Encoding::ASCII_8BIT)

      line, column = Input.position_for(preceding || chunk, byte_offset)
      raise EncodingError.new(
        "source must be UTF-8 or US-ASCII",
        code: "invalid_encoding",
        filename: filename,
        byte_offset: byte_offset,
        end_byte_offset: byte_offset + [chunk.bytesize, 1].min,
        line: line,
        column: column,
        excerpt: limit_excerpt(preceding || String.new(encoding: Encoding::BINARY), chunk, byte_offset)
      )
    end

    def self.validate_parse_options!(options)
      merged = DEFAULT_OPTIONS.merge(options)
      validate_limits_option!(merged.fetch(:limits))
      validate_diagnostics_option!(merged.fetch(:diagnostics))
      validate_boolean_option!(merged.fetch(:freeze), :freeze)
      validate_boolean_option!(merged.fetch(:warn_duplicate_keys), :warn_duplicate_keys)
      validate_enum_option!(RubyValueBuilder::VALID_DUPLICATE_POLICIES, merged.fetch(:duplicate_keys), :duplicate_keys)
      validate_enum_option!(RubyValueBuilder::VALID_NUMBER_MODES, merged.fetch(:number_mode), :number_mode)
      validate_enum_option!(RubyValueBuilder::VALID_STRING_MODES, merged.fetch(:string_mode), :string_mode)
      validate_enum_option!([:error, :replace], merged.fetch(:lone_surrogate), :lone_surrogate)
    end

    def self.limit_excerpt(source, chunk, byte_offset, radius: 40)
      start_byte = [byte_offset - radius, 0].max
      finish_byte = byte_offset + radius
      excerpt = String.new(encoding: Encoding::BINARY)
      if start_byte < source.bytesize
        excerpt << source.byteslice(start_byte...[finish_byte, source.bytesize].min).to_s.b
      end
      chunk_start = [start_byte - source.bytesize, 0].max
      chunk_finish = [finish_byte - source.bytesize, 0].max
      excerpt << chunk.byteslice(chunk_start...chunk_finish).to_s.b
      excerpt.force_encoding(Encoding::UTF_8).scrub
    end

    def initialize(source, **options)
      self.class.send(:validate_option_keys!, options, PARSE_OPTION_KEYS)
      @options = DEFAULT_OPTIONS.merge(options)
      validate_options
      @input = Input.new(
        source,
        limits: @options.fetch(:limits),
        filename: @options.fetch(:filename)
      )
    end

    def parse
      builder = RubyValueBuilder.new(
        number_mode: @options.fetch(:number_mode),
        string_mode: @options.fetch(:string_mode),
        lone_surrogate: @options.fetch(:lone_surrogate),
        duplicate_keys: @options.fetch(:duplicate_keys),
        limits: @options.fetch(:limits),
        diagnostics: @options.fetch(:diagnostics),
        warn_duplicate_keys: @options.fetch(:warn_duplicate_keys),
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
      self.class.send(:validate_parse_options!, @options)
    end

    def self.validate_option_keys!(options, allowed_keys)
      unknown_options = options.keys - allowed_keys
      return if unknown_options.empty?

      raise ArgumentError, "unknown options: #{unknown_options.map(&:to_s).sort.join(', ')}"
    end

    def self.validate_limits_option!(limits)
      return if limits.is_a?(Limits)

      raise ArgumentError, "limits must be a JSON5::Limits"
    end

    def self.validate_diagnostics_option!(diagnostics)
      return if diagnostics.nil? || diagnostics == :ignore || diagnostics.is_a?(Array) || diagnostics.respond_to?(:call)

      raise ArgumentError, "diagnostics must be an Array, callable, :ignore, or nil"
    end

    def self.validate_boolean_option!(value, name)
      return if value == true || value == false

      raise ArgumentError, "#{name} must be true or false"
    end

    def self.validate_enum_option!(allowed, value, name)
      return if allowed.include?(value)

      raise ArgumentError, "#{name} must be one of #{allowed.inspect}"
    end

    def translate_parse_error(error)
      internal_expected = error.respond_to?(:expected_tokens) ? contextual_expected(error.expected_tokens) : nil
      internal_unexpected = error.respond_to?(:token_name) ? error.token_name : nil
      trailing_tokens = internal_unexpected != "$eof" && internal_expected&.include?("$eof") &&
        @lexer&.last_token_nesting_depth == 0
      expected = trailing_tokens ? ["end of input"] : PublicTokenNames.expected(internal_expected)
      unexpected = PublicTokenNames.name(internal_unexpected || "token")
      token = @lexer&.last_token
      message = "unexpected #{unexpected}"
      message += "; expected #{expected.join(', ')}" if expected && !expected.empty?
      ParseError.new(
        message,
        code: trailing_tokens ? "trailing_tokens" : "unexpected_token",
        filename: @options.fetch(:filename),
        byte_offset: token&.start_byte || @input.index,
        end_byte_offset: token&.end_byte || @input.index,
        line: token&.line || @input.line,
        column: token&.column || @input.column,
        unexpected: unexpected,
        expected: expected
      )
    end

    def contextual_expected(expected_tokens)
      expected = Array(expected_tokens).dup
      case @lexer&.last_token_container
      when "{"
        expected -= ["$eof", "']'"]
      when "["
        expected -= ["$eof", "'}'"]
      end
      expected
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
