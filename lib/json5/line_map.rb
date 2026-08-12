# frozen_string_literal: true

module JSON5
  class LineMap
    def initialize(source)
      Input.new(source, limits: Limits.unbounded)
      @source = source
      @line_starts = build_line_starts.freeze
      freeze
    end

    def position(byte_offset)
      line, column = line_column(byte_offset)
      Input::Position.new(byte_offset, line, column)
    end

    def line_column(byte_offset)
      validate_byte_offset!(byte_offset)

      next_line = @line_starts.bsearch_index { |start_byte| start_byte > byte_offset }
      if crlf_middle?(byte_offset)
        return [next_line + 1, 1]
      end

      line_index = (next_line || @line_starts.length) - 1
      [line_index + 1, column_at(@line_starts.fetch(line_index), byte_offset)]
    end

    private

    def build_line_starts
      starts = [0]
      index = 0
      while index < @source.bytesize
        byte = @source.getbyte(index)
        if byte == 0x0d
          index += @source.getbyte(index + 1) == 0x0a ? 2 : 1
          starts << index
        elsif byte == 0x0a
          index += 1
          starts << index
        elsif unicode_line_separator_at?(index)
          index += 3
          starts << index
        else
          index += utf8_width(byte)
        end
      end
      starts
    end

    def column_at(line_start, byte_offset)
      column = 1
      index = line_start
      while index < byte_offset
        width = utf8_width(@source.getbyte(index))
        break if index + width > byte_offset

        index += width
        column += 1
      end
      column
    end

    def crlf_middle?(byte_offset)
      byte_offset.positive? &&
        @source.getbyte(byte_offset) == 0x0a &&
        @source.getbyte(byte_offset - 1) == 0x0d
    end

    def unicode_line_separator_at?(index)
      @source.getbyte(index) == 0xe2 &&
        @source.getbyte(index + 1) == 0x80 &&
        [0xa8, 0xa9].include?(@source.getbyte(index + 2))
    end

    def utf8_width(byte)
      return 1 if byte < 0x80
      return 2 if byte < 0xe0
      return 3 if byte < 0xf0

      4
    end

    def validate_byte_offset!(byte_offset)
      raise TypeError, "byte offset must be an Integer" unless byte_offset.is_a?(Integer)
      return if byte_offset.between?(0, @source.bytesize)

      raise RangeError, "byte offset is outside the source"
    end
  end
end
