# frozen_string_literal: true

module JSON5
  Token = Data.define(:kind, :value, :start_byte, :end_byte, :line, :column, :raw, :leading_trivia)
  Trivia = Data.define(:kind, :start_byte, :end_byte, :raw)
end
