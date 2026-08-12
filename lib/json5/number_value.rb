# frozen_string_literal: true

module JSON5
  class NumberValue
    attr_reader :raw, :kind

    def initialize(raw, kind: nil)
      @raw = raw.to_s.freeze
      @kind = (kind || classify(@raw)).to_sym
      freeze
    end

    def to_native
      case kind
      when :infinity
        raw.start_with?("-") ? -Float::INFINITY : Float::INFINITY
      when :nan
        Float::NAN
      when :hex
        sign = raw.start_with?("-") ? -1 : 1
        sign * Integer(raw.delete_prefix("+").delete_prefix("-"), 16)
      when :integer
        return -0.0 if raw == "-0"
        Integer(raw, 10)
      else
        decimal_to_float
      end
    end

    def to_f
      return hex_to_f if kind == :hex

      to_native.to_f
    end

    private

    def decimal_to_float
      normalized = raw.dup
      body_start = normalized.start_with?("+", "-") ? 1 : 0
      normalized.insert(body_start, "0") if normalized.getbyte(body_start) == 0x2e
      decimal_point = normalized.index(".", body_start)
      if decimal_point && [nil, 0x45, 0x65].include?(normalized.getbyte(decimal_point + 1))
        normalized.insert(decimal_point + 1, "0")
      end
      Float(normalized)
    end

    def classify(value)
      body = value.delete_prefix("+").delete_prefix("-")
      return :infinity if body == "Infinity"
      return :nan if body == "NaN"
      return :hex if body.start_with?("0x", "0X")
      return :integer if !body.include?(".") && !body.include?("e") && !body.include?("E")

      :float
    end

    def hex_to_f
      negative = raw.start_with?("-")
      digits = raw.delete_prefix("+").delete_prefix("-").delete_prefix("0x").delete_prefix("0X")
      first_nonzero = digits.index(/[1-9a-fA-F]/)
      return negative ? -0.0 : 0.0 unless first_nonzero

      first_digit = digits.getbyte(first_nonzero)
      first_digit -= 0x30 if first_digit <= 0x39
      first_digit -= 0x37 if first_digit >= 0x41 && first_digit <= 0x46
      first_digit -= 0x57 if first_digit >= 0x61 && first_digit <= 0x66
      leading_bits = first_digit.bit_length
      first_bit = first_nonzero * 4 + (4 - leading_bits)
      bit_length = digits.bytesize * 4 - first_bit
      exponent = bit_length - 1
      return negative ? -Float::INFINITY : Float::INFINITY if exponent > 1023

      significand = 0
      [bit_length, 53].min.times { |index| significand = (significand << 1) | hex_bit(digits, first_bit + index) }
      if bit_length > 53
        guard = hex_bit(digits, first_bit + 53)
        sticky = ((first_bit + 54)...digits.bytesize * 4).any? { |index| hex_bit(digits, index) == 1 }
        significand += 1 if guard == 1 && (sticky || significand.odd?)
        if significand == (1 << 53)
          significand >>= 1
          exponent += 1
          return negative ? -Float::INFINITY : Float::INFINITY if exponent > 1023
        end
      else
        significand <<= (53 - bit_length)
      end

      result = significand.to_f * (2.0**(exponent - 52))
      negative ? -result : result
    end

    def hex_bit(digits, bit_index)
      byte = digits.getbyte(bit_index / 4)
      nibble = if byte <= 0x39
                 byte - 0x30
               elsif byte <= 0x46
                 byte - 0x37
               else
                 byte - 0x57
               end
      (nibble >> (3 - (bit_index % 4))) & 1
    end
  end
end
