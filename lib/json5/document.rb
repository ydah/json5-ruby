# frozen_string_literal: true

module JSON5
  class Document
    attr_reader :source, :root, :diagnostics, :trailing_trivia, :line_map

    def initialize(source:, root:, diagnostics:, trailing_trivia: [])
      @source = source
      @root = root
      @diagnostics = diagnostics.dup.freeze
      @trailing_trivia = trailing_trivia.dup.freeze
      @line_map = LineMap.new(source)
      freeze
    end

    def raw
      source
    end
  end
end
