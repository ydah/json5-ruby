# frozen_string_literal: true

module JSON5
  class ECMAString
    attr_reader :code_units

    def initialize(code_units)
      unless code_units.all? { |unit| unit.is_a?(Integer) && unit.between?(0, 0xffff) }
        raise ArgumentError, "code units must be UTF-16 integers"
      end
      @code_units = code_units.dup.freeze
      freeze
    end

    def each_code_unit(&block)
      return enum_for(__method__) unless block
      code_units.each(&block)
    end

    def length
      code_units.length
    end

    def empty?
      code_units.empty?
    end

    def eql?(other)
      other.is_a?(ECMAString) && code_units == other.code_units
    end
    alias == eql?

    def hash
      code_units.hash
    end

    def lone_surrogate?
      index = 0
      while index < code_units.length
        unit = code_units[index]
        if surrogate_pair_at?(index)
          index += 2
          next
        end
        return true if high_surrogate?(unit) || low_surrogate?(unit)

        index += 1
      end
      false
    end

    def to_utf8(lone_surrogate: :error)
      result = String.new(encoding: Encoding::UTF_8)
      index = 0
      while index < code_units.length
        unit = code_units[index]
        if surrogate_pair_at?(index)
          codepoint = 0x10000 + ((unit - 0xd800) << 10) + code_units[index + 1] - 0xdc00
          append_codepoint(result, codepoint)
          index += 2
          next
        end

        if high_surrogate?(unit) || low_surrogate?(unit)
          case lone_surrogate
          when :error
            raise ConversionError.new(
              "lone surrogate cannot be represented as UTF-8",
              code: "lone_surrogate"
            )
          when :replace
            append_codepoint(result, 0xfffd)
          else
            raise ArgumentError, "unknown lone_surrogate policy: #{lone_surrogate.inspect}"
          end
        else
          append_codepoint(result, unit)
        end
        index += 1
      end
      result
    end

    def to_s
      to_utf8
    end

    private

    def high_surrogate?(unit)
      unit.between?(0xd800, 0xdbff)
    end

    def low_surrogate?(unit)
      unit.between?(0xdc00, 0xdfff)
    end

    def surrogate_pair_at?(index)
      high_surrogate?(code_units[index]) && index + 1 < code_units.length && low_surrogate?(code_units[index + 1])
    end

    def append_codepoint(result, codepoint)
      result << [codepoint].pack("U")
    end
  end
end
