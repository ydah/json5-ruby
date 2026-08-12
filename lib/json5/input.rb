# frozen_string_literal: true

module JSON5
  class Input
    Position = Data.define(:byte_offset, :line, :column)

    attr_reader :source, :index, :line, :column, :line_start_byte

    def initialize(source, limits: Limits.default)
      unless source.is_a?(String)
        raise TypeError, "source must be a String"
      end
      unless [Encoding::UTF_8, Encoding::US_ASCII].include?(source.encoding)
        raise EncodingError.new("source must be UTF-8 or US-ASCII", code: "invalid_encoding")
      end
      unless source.valid_encoding?
        raise EncodingError.new("source is not valid UTF-8", code: "invalid_encoding")
      end
      if limits.max_input_bytes && source.bytesize > limits.max_input_bytes
        raise LimitError.new(
          "input exceeds max_input_bytes",
          code: "maximum_input_size_exceeded",
          byte_offset: limits.max_input_bytes,
          end_byte_offset: source.bytesize,
          excerpt: excerpt_for(source, limits.max_input_bytes)
        )
      end

      @source = source
      @limits = limits
      @index = 0
      @line = 1
      @column = 1
      @line_start_byte = 0
    end

    def eof?
      index >= source.bytesize
    end

    def peek_byte(offset = 0)
      source.getbyte(index + offset)
    end

    def mark
      Position.new(index, line, column)
    end

    def position
      mark
    end

    def byteslice(start_byte, end_byte = index)
      source.byteslice(start_byte...end_byte)
    end

    def remaining
      source.bytesize - index
    end

    def consume_byte
      byte = peek_byte
      return nil unless byte
      @index += 1
      @column += 1
      byte
    end

    def consume_ascii(expected = nil)
      byte = peek_byte
      if expected && byte != expected
        raise ArgumentError, "expected byte #{expected}, got #{byte.inspect}"
      end
      consume_byte
    end

    def consume_bytes(count)
      count.times { consume_byte }
    end

    def peek_codepoint
      return [nil, 0] if eof?
      byte = peek_byte
      return [byte, 1] if byte < 0x80
      decode_utf8(index)
    end

    def consume_codepoint
      codepoint, width = peek_codepoint
      return [nil, 0] unless codepoint
      if codepoint == 0x0d
        width += 1 if peek_byte(width) == 0x0a
        @index += width
        advance_line
      elsif line_terminator?(codepoint)
        @index += width
        advance_line
      else
        @index += width
        @column += 1
      end
      [codepoint, width]
    end

    def line_terminator?(codepoint)
      codepoint == 0x0a || codepoint == 0x0d || codepoint == 0x2028 || codepoint == 0x2029
    end

    def excerpt_at(byte_offset, radius: 40)
      start_byte = [byte_offset - radius, 0].max
      finish_byte = [byte_offset + radius, source.bytesize].min
      source.byteslice(start_byte...finish_byte)&.scrub
    end

    private

    def advance_line
      @line += 1
      @column = 1
      @line_start_byte = index
    end

    def decode_utf8(offset)
      first = source.getbyte(offset)
      width, codepoint, minimum = utf8_shape(first)
      bytes = (1...width).map { |delta| source.getbyte(offset + delta) }
      unless bytes.all? { |byte| byte && byte.between?(0x80, 0xbf) }
        invalid_utf8!(offset)
      end
      codepoint = bytes.reduce(codepoint) { |value, byte| (value << 6) | (byte & 0x3f) }
      invalid_utf8!(offset) if codepoint < minimum || codepoint > 0x10ffff || codepoint.between?(0xd800, 0xdfff)
      [codepoint, width]
    end

    def utf8_shape(first)
      case first
      when 0xc2..0xdf then [2, first & 0x1f, 0x80]
      when 0xe0..0xef then [3, first & 0x0f, 0x800]
      when 0xf0..0xf4 then [4, first & 0x07, 0x10000]
      else invalid_utf8!(index)
      end
    end

    def invalid_utf8!(offset)
      raise EncodingError.new(
        "invalid UTF-8 sequence",
        code: "invalid_encoding",
        byte_offset: offset,
        end_byte_offset: [offset + 1, source.bytesize].min,
        line: line,
        column: column,
        excerpt: excerpt_at(offset)
      )
    end

    def excerpt_for(source, byte_offset, radius: 40)
      start_byte = [byte_offset - radius, 0].max
      finish_byte = [byte_offset + radius, source.bytesize].min
      source.byteslice(start_byte...finish_byte)&.dup&.force_encoding(Encoding::UTF_8)&.scrub
    end
  end
end
