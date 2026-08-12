# frozen_string_literal: true

module JSON5
  class Token
    attr_reader :kind, :value, :start_byte, :end_byte, :line, :column, :leading_trivia

    def initialize(kind, value, start_byte, end_byte, line, column, raw = nil, leading_trivia = [], source: nil)
      @kind = kind
      @value = value
      @start_byte = start_byte
      @end_byte = end_byte
      @line = line
      @column = column
      @raw = raw&.freeze
      @source = source
      @leading_trivia = leading_trivia
      freeze
    end

    def raw
      @raw || @source&.byteslice(start_byte...end_byte)
    end
  end

  Trivia = Data.define(:kind, :start_byte, :end_byte, :raw)
end
