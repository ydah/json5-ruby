# frozen_string_literal: true

module JSON5
  class Node
    attr_reader :type, :source, :start_byte, :end_byte, :leading_trivia, :trailing_trivia

    def initialize(type:, source:, start_byte:, end_byte:, leading_trivia: [], trailing_trivia: [])
      @type = type.to_sym
      @source = source
      @start_byte = start_byte
      @end_byte = end_byte
      @leading_trivia = leading_trivia.freeze
      @trailing_trivia = trailing_trivia.freeze
      freeze
    end

    def raw
      source.byteslice(start_byte...end_byte)
    end
  end

  class StringNode < Node
    attr_reader :code_units, :quote

    def initialize(code_units:, quote:, **attributes)
      @code_units = code_units
      @quote = quote
      super(type: :string, **attributes)
    end
  end

  class NumberNode < Node
    attr_reader :classification, :sign, :lexeme

    def initialize(classification:, sign:, lexeme:, **attributes)
      @classification = classification
      @sign = sign
      @lexeme = lexeme.freeze
      super(type: :number, **attributes)
    end
  end

  class IdentifierNameNode < Node
    attr_reader :code_units

    def initialize(code_units:, **attributes)
      @code_units = code_units
      super(type: :identifier_name, **attributes)
    end
  end

  class LiteralNode < Node
    attr_reader :value

    def initialize(value:, **attributes)
      @value = value
      super(type: :literal, **attributes)
    end
  end

  class MemberNode < Node
    attr_reader :name, :value, :colon_start_byte, :colon_end_byte, :colon_leading_trivia

    def initialize(name:, value:, colon_start_byte:, colon_end_byte:, colon_leading_trivia: [], **attributes)
      @name = name
      @value = value
      @colon_start_byte = colon_start_byte
      @colon_end_byte = colon_end_byte
      @colon_leading_trivia = colon_leading_trivia.freeze
      super(type: :member, **attributes)
    end
  end

  class ObjectNode < Node
    attr_reader :members

    def initialize(members:, **attributes)
      @members = members.freeze
      super(type: :object, **attributes)
    end
  end

  class ArrayNode < Node
    attr_reader :elements, :element_trailing_trivia

    def initialize(elements:, element_trailing_trivia: [], **attributes)
      @elements = elements.freeze
      @element_trailing_trivia = element_trailing_trivia.freeze
      super(type: :array, **attributes)
    end
  end
end
