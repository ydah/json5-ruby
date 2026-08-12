# frozen_string_literal: true

module JSON5
  class Error < StandardError
    attr_reader :code, :filename, :byte_offset, :end_byte_offset, :line,
      :column, :unexpected, :expected, :excerpt

    def initialize(message = nil, code: "parse_error", filename: nil,
                   byte_offset: nil, end_byte_offset: nil, line: nil,
                   column: nil, unexpected: nil, expected: nil, excerpt: nil)
      @code = code.to_s.freeze
      @filename = filename
      @byte_offset = byte_offset
      @end_byte_offset = end_byte_offset
      @line = line
      @column = column
      @unexpected = unexpected
      @expected = expected&.map(&:to_s)&.freeze
      @excerpt = excerpt
      super(message || @code)
    end

    def to_h
      {
        code: code,
        message: message,
        filename: filename,
        byte_offset: byte_offset,
        end_byte_offset: end_byte_offset,
        line: line,
        column: column,
        unexpected: unexpected,
        expected: expected,
        excerpt: excerpt
      }
    end

    def with_context(filename: self.filename, byte_offset: self.byte_offset,
                     end_byte_offset: self.end_byte_offset, line: self.line,
                     column: self.column, excerpt: self.excerpt)
      return self if self.byte_offset && self.end_byte_offset && self.line && self.column && self.excerpt

      enriched = self.class.new(
        message,
        code: code,
        filename: filename,
        byte_offset: byte_offset,
        end_byte_offset: end_byte_offset,
        line: line,
        column: column,
        unexpected: unexpected,
        expected: expected,
        excerpt: excerpt
      )
      enriched.set_backtrace(backtrace) if backtrace
      enriched
    end
  end

  class EncodingError < Error; end
  class LexError < Error; end
  class ParseError < Error; end
  class DuplicateKeyError < ParseError; end
  class DepthError < Error; end
  class LimitError < Error; end
  class ConversionError < Error; end
end
