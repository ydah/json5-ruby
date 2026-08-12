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
        Float(raw)
      end
    end

    def to_f
      to_native.to_f
    end

    private

    def classify(value)
      body = value.delete_prefix("+").delete_prefix("-")
      return :infinity if body == "Infinity"
      return :nan if body == "NaN"
      return :hex if body.start_with?("0x", "0X")
      return :integer if !body.include?(".") && !body.include?("e") && !body.include?("E")

      :float
    end
  end
end
