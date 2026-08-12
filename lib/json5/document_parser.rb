# frozen_string_literal: true

module JSON5
  class DocumentParser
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
      @current = nil
    end

    def parse
      root = parse_value
      eof = advance
      trailing = eof.leading_trivia
      unless eof.kind == :EOF
        fail_parse("trailing_tokens", "multiple top-level values are not allowed", eof)
      end
      Document.new(source: @source, root: root, diagnostics: @diagnostics, trailing_trivia: trailing)
    end

    private

    def parse_value
      token = advance
      case token.kind
      when "{" then parse_object(token)
      when "[" then parse_array(token)
      when :STRING then scalar_string(token)
      when :NUMBER, :INFINITY, :NAN then scalar_number(token)
      when :TRUE then scalar_literal(token, true)
      when :FALSE then scalar_literal(token, false)
      when :NULL then scalar_literal(token, nil)
      else
        fail_parse("unexpected_token", "expected a JSON5 value", token)
      end
    end

    def parse_object(open)
      members = []
      trailing_trivia = []
      close = advance
      unless close.kind == "}"
        @current = close
        loop do
          name = parse_member_name
          colon = advance
          fail_parse("unexpected_token", "expected ':' after object member name", colon) unless colon.kind == ":"
          value = parse_value
          enforce_entry_limit(members.length + 1)
          separator = advance
          member_trailing_trivia = separator.kind == "," ? separator.leading_trivia : []
          members << MemberNode.new(
            name: name,
            value: value,
            colon_start_byte: colon.start_byte,
            colon_end_byte: colon.end_byte,
            source: @source,
            start_byte: name.start_byte,
            end_byte: value.end_byte,
            leading_trivia: name.leading_trivia,
            trailing_trivia: member_trailing_trivia,
            colon_leading_trivia: colon.leading_trivia
          )
          if separator.kind == "}"
            close = separator
            trailing_trivia = close.leading_trivia
            break
          end
          fail_parse("unexpected_token", "expected ',' or '}' in object", separator) unless separator.kind == ","
          if peek.kind == "}"
            close = advance
            trailing_trivia = close.leading_trivia
            break
          end
        end
      else
        trailing_trivia = close.leading_trivia
      end
      ObjectNode.new(
        members: members,
        source: @source,
        start_byte: open.start_byte,
        end_byte: close.end_byte,
        leading_trivia: open.leading_trivia,
        trailing_trivia: trailing_trivia
      )
    end

    def parse_array(open)
      elements = []
      element_trailing_trivia = []
      trailing_trivia = []
      close = advance
      unless close.kind == "]"
        @current = close
        loop do
          element = parse_value
          enforce_entry_limit(elements.length + 1)
          elements << element
          separator = advance
          element_trailing_trivia << (separator.kind == "," ? separator.leading_trivia : [])
          if separator.kind == "]"
            close = separator
            trailing_trivia = close.leading_trivia
            break
          end
          fail_parse("unexpected_token", "expected ',' or ']' in array", separator) unless separator.kind == ","
          if peek.kind == "]"
            close = advance
            trailing_trivia = close.leading_trivia
            break
          end
        end
      else
        trailing_trivia = close.leading_trivia
      end
      ArrayNode.new(
        elements: elements,
        element_trailing_trivia: element_trailing_trivia,
        source: @source,
        start_byte: open.start_byte,
        end_byte: close.end_byte,
        leading_trivia: open.leading_trivia,
        trailing_trivia: trailing_trivia
      )
    end

    def parse_member_name
      token = advance
      case token.kind
      when :STRING
        scalar_string(token)
      when :IDENTIFIER_NAME
        IdentifierNameNode.new(
          code_units: token.value,
          source: @source,
          start_byte: token.start_byte,
          end_byte: token.end_byte,
          leading_trivia: token.leading_trivia
        )
      when :TRUE, :FALSE, :NULL
        IdentifierNameNode.new(
          code_units: token.value,
          source: @source,
          start_byte: token.start_byte,
          end_byte: token.end_byte,
          leading_trivia: token.leading_trivia
        )
      when :INFINITY, :NAN
        IdentifierNameNode.new(
          code_units: ECMAString.new(token.value.raw.each_codepoint.to_a),
          source: @source,
          start_byte: token.start_byte,
          end_byte: token.end_byte,
          leading_trivia: token.leading_trivia
        )
      else
        fail_parse("unexpected_token", "expected an object member name", token)
      end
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

    def scalar_number(token)
      value = token.value.is_a?(NumberValue) ? token.value : NumberValue.new(token.value)
      NumberNode.new(
        classification: value.kind,
        sign: value.raw.start_with?("-") ? :- : value.raw.start_with?("+") ? :+ : nil,
        lexeme: token.raw,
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

    def advance
      token = @current || @lexer.next_token
      @current = nil
      token
    end

    def peek
      @current ||= @lexer.next_token
    end

    def fail_parse(code, message, token)
      raise ParseError.new(
        message,
        code: code,
        filename: @filename,
        byte_offset: token.start_byte,
        end_byte_offset: token.end_byte,
        line: token.line,
        column: token.column,
        unexpected: token.kind.to_s,
        excerpt: @input.excerpt_at(token.start_byte)
      )
    end

    def enforce_entry_limit(count)
      return unless @limits.max_container_entries && count > @limits.max_container_entries
      token = @lexer.last_token || @current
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
  end
end
