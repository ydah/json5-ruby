# frozen_string_literal: true

module JSON5
  class DocumentParser
    MemberParts = Struct.new(:name, :value, :colon, :comma)
    ElementParts = Struct.new(:elements, :commas)

    def initialize(source, limits:, diagnostics:, filename:, preserve_trivia: true, collected_diagnostics: [])
      @source = source
      @limits = limits
      @input = Input.new(source, limits: limits, filename: filename)
      @lexer = Lexer.new(
        @input,
        limits: limits,
        diagnostics: diagnostics,
        filename: filename,
        preserve_trivia: preserve_trivia
      )
      @filename = filename
      @diagnostics = collected_diagnostics
      @value_tokens = {}
      @eof_token = nil
    end

    def parse
      root = GeneratedParser.new(@lexer, self).parse_tokens
      Document.new(
        source: @source,
        root: root,
        diagnostics: @diagnostics,
        trailing_trivia: @eof_token&.leading_trivia || []
      )
    rescue JSON5::Error => error
      raise enrich_error(error)
    rescue Ibex::Runtime::ParseError => error
      raise enrich_error(translate_parse_error(error))
    end

    def observe_token(token)
      @last_token = token
      @value_tokens[token.value.object_id] = token if token.value
      @eof_token = token if token.kind == :EOF
    end

    def retain_punctuation_tokens?
      true
    end

    def string(value)
      scalar_string(take_value_token(value))
    end

    def number(value)
      scalar_number(take_value_token(value))
    end

    def literal(value, result)
      scalar_literal(take_value_token(value), result)
    end

    def member_name(value)
      token = take_value_token(value)
      return scalar_string(token) if token.kind == :STRING

      code_units = if value.is_a?(ECMAString)
                     value
                   else
                     ECMAString.new(value.raw.each_codepoint.to_a)
                   end
      IdentifierNameNode.new(
        code_units: code_units,
        source: @source,
        start_byte: token.start_byte,
        end_byte: token.end_byte,
        leading_trivia: token.leading_trivia
      )
    end

    def member(name, colon, value)
      MemberParts.new(name, value, colon, nil)
    end

    def object(members, open, close, trailing_comma = nil)
      members.last.comma = trailing_comma if trailing_comma && !members.empty?
      nodes = members.map do |parts|
        MemberNode.new(
          name: parts.name,
          value: parts.value,
          colon_start_byte: parts.colon.start_byte,
          colon_end_byte: parts.colon.end_byte,
          source: @source,
          start_byte: parts.name.start_byte,
          end_byte: parts.value.end_byte,
          trailing_trivia: parts.comma ? parts.comma.leading_trivia : [],
          colon_leading_trivia: parts.colon.leading_trivia
        )
      end
      ObjectNode.new(
        members: nodes,
        source: @source,
        start_byte: open.start_byte,
        end_byte: close.end_byte,
        leading_trivia: open.leading_trivia,
        trailing_trivia: close.leading_trivia
      )
    end

    def array(parts, open, close, trailing_comma = nil)
      element_parts = parts.is_a?(ElementParts) ? parts : ElementParts.new(parts, [])
      element_parts.commas << trailing_comma if trailing_comma
      trailing = element_parts.elements.each_index.map do |index|
        comma = element_parts.commas[index]
        comma ? comma.leading_trivia : []
      end
      ArrayNode.new(
        elements: element_parts.elements,
        element_trailing_trivia: trailing,
        source: @source,
        start_byte: open.start_byte,
        end_byte: close.end_byte,
        leading_trivia: open.leading_trivia,
        trailing_trivia: close.leading_trivia
      )
    end

    def member_list(member)
      enforce_entry_limit(1)
      [member]
    end

    def append_member(members, member, comma)
      enforce_entry_limit(members.length + 1)
      members.last.comma = comma
      members << member
    end

    def element_list(element)
      enforce_entry_limit(1)
      ElementParts.new([element], [])
    end

    def append_element(parts, element, comma)
      enforce_entry_limit(parts.elements.length + 1)
      parts.commas << comma
      parts.elements << element
      parts
    end

    private

    def take_value_token(value)
      @value_tokens.delete(value.object_id) || raise("missing scalar token")
    end

    def scalar_string(token)
      StringNode.new(
        code_units: token.value,
        quote: @source.getbyte(token.start_byte),
        escape_spans: string_escape_spans(token),
        source: @source,
        start_byte: token.start_byte,
        end_byte: token.end_byte,
        leading_trivia: token.leading_trivia
      )
    end

    def scalar_number(token)
      value = token.value.is_a?(NumberValue) ? token.value : NumberValue.new(token.value)
      classification = %i[integer float].include?(value.kind) ? :decimal : value.kind
      NumberNode.new(
        classification: classification,
        sign: value.raw.start_with?("-") ? :- : value.raw.start_with?("+") ? :+ : nil,
        source: @source,
        start_byte: token.start_byte,
        end_byte: token.end_byte,
        leading_trivia: token.leading_trivia
      )
    end

    def scalar_literal(token, value)
      LiteralNode.new(
        value: value,
        source: @source,
        start_byte: token.start_byte,
        end_byte: token.end_byte,
        leading_trivia: token.leading_trivia
      )
    end

    def string_escape_spans(token)
      spans = []
      index = token.start_byte + 1
      content_end = token.end_byte - 1
      while index < content_end
        unless @source.getbyte(index) == 0x5c
          index += utf8_width(@source.getbyte(index))
          next
        end

        start_byte = index
        index = escape_end_byte(index + 1)
        spans << ByteSpan.new(start_byte, index)
      end
      spans
    end

    def escape_end_byte(marker_byte)
      marker = @source.getbyte(marker_byte)
      return marker_byte + 3 if marker == 0x78
      return marker_byte + 5 if marker == 0x75
      return marker_byte + 2 if marker == 0x0d && @source.getbyte(marker_byte + 1) == 0x0a

      marker_byte + utf8_width(marker)
    end

    def utf8_width(byte)
      return 1 if byte < 0x80
      return 2 if byte < 0xe0
      return 3 if byte < 0xf0

      4
    end

    def enforce_entry_limit(count)
      return unless @limits.max_container_entries && count > @limits.max_container_entries

      token = @last_token
      offset = token&.start_byte || @input.index
      raise LimitError.new(
        "container exceeds max_container_entries",
        code: "maximum_container_entries_exceeded",
        filename: @filename,
        byte_offset: offset,
        end_byte_offset: token&.end_byte || offset,
        line: token&.line || @input.line,
        column: token&.column || @input.column,
        excerpt: @input.excerpt_at(offset)
      )
    end

    def translate_parse_error(error)
      internal_expected = error.respond_to?(:expected_tokens) ? contextual_expected(error.expected_tokens) : nil
      internal_unexpected = error.respond_to?(:token_name) ? error.token_name : nil
      trailing_tokens = internal_unexpected != "$eof" && internal_expected&.include?("$eof") &&
        @lexer.last_token_nesting_depth == 0
      expected = trailing_tokens ? ["end of input"] : PublicTokenNames.expected(internal_expected)
      unexpected = PublicTokenNames.name(internal_unexpected || "token")
      token = @lexer.last_token
      message = "unexpected #{unexpected}"
      message += "; expected #{expected.join(', ')}" if expected && !expected.empty?
      ParseError.new(
        message,
        code: trailing_tokens ? "trailing_tokens" : "unexpected_token",
        filename: @filename,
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
      case @lexer.last_token_container
      when "{"
        expected -= ["$eof", "']'"]
      when "["
        expected -= ["$eof", "'}'"]
      end
      expected
    end

    def enrich_error(error)
      return error if error.byte_offset && error.end_byte_offset && error.line && error.column && error.excerpt

      token = @lexer.last_token
      offset = error.byte_offset || token&.start_byte || @input.index
      finish = error.end_byte_offset || token&.end_byte || @input.index
      error.with_context(
        filename: error.filename || @filename,
        byte_offset: offset,
        end_byte_offset: finish,
        line: error.line || token&.line || @input.line,
        column: error.column || token&.column || @input.column,
        excerpt: error.excerpt || @input.excerpt_at(offset)
      )
    end
  end
end
