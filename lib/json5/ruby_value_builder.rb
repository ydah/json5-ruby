# frozen_string_literal: true

module JSON5
  class RubyValueBuilder
    VALID_DUPLICATE_POLICIES = %i[last first error preserve].freeze
    VALID_NUMBER_MODES = %i[native float lexeme].freeze
    VALID_STRING_MODES = %i[ruby code_units].freeze

    def initialize(number_mode: :native, string_mode: :ruby, lone_surrogate: :error,
                   duplicate_keys: :last, limits: Limits.default, diagnostics: nil,
                   freeze_values: false)
      validate_option!(VALID_NUMBER_MODES, number_mode, :number_mode)
      validate_option!(VALID_STRING_MODES, string_mode, :string_mode)
      validate_option!(%i[error replace], lone_surrogate, :lone_surrogate)
      validate_option!(VALID_DUPLICATE_POLICIES, duplicate_keys, :duplicate_keys)
      if lone_surrogate == :replace && string_mode == :ruby && duplicate_keys != :preserve
        @replace_surrogates = true
      end
      @number_mode = number_mode
      @string_mode = string_mode
      @lone_surrogate = lone_surrogate
      @duplicate_keys = duplicate_keys
      @limits = limits
      @diagnostics = DiagnosticSink.build(diagnostics)
      @freeze_values = freeze_values
    end

    def string(value)
      result = case @string_mode
      when :code_units
        value
      else
        emit_lone_surrogate_warning(value) if @lone_surrogate == :replace
        value.to_utf8(lone_surrogate: @lone_surrogate)
      end
      @freeze_values ? deep_freeze(result) : result
    end

    def number(value)
      number_value = value.is_a?(NumberValue) ? value : NumberValue.new(value)
      result = case @number_mode
      when :lexeme
        number_value
      when :float
        convert_float(number_value)
      else
        number_value.to_native
      end
      @freeze_values ? deep_freeze(result) : result
    end

    def member_name(value)
      return value if @string_mode == :code_units && value.is_a?(ECMAString)
      raw = value.is_a?(NumberValue) ? value.raw : value
      return raw.to_s if raw.is_a?(String)

      begin
        value.to_utf8(lone_surrogate: :error)
      rescue ConversionError => error
        raise ConversionError.new(
          "lone surrogate cannot be used as a Ruby Hash key",
          code: "lone_surrogate_key",
          byte_offset: error.byte_offset
        )
      end
    end

    def object(members)
      enforce_entry_limit(members.length)
      return ObjectValue.new(members) if @duplicate_keys == :preserve

      result = {}
      members.each do |key, value|
        if result.key?(key)
          case @duplicate_keys
          when :first
            next
          when :error
            raise DuplicateKeyError.new("duplicate object member name", code: "duplicate_key")
          end
        end
        result[key] = value
      end
      @freeze_values ? deep_freeze(result) : result
    end

    def member_list(member)
      enforce_entry_limit(1)
      [member]
    end

    def append_member(members, member)
      enforce_entry_limit(members.length + 1)
      members << member
    end

    def array(values)
      enforce_entry_limit(values.length)
      result = values
      @freeze_values ? deep_freeze(result) : result
    end

    def element_list(element)
      enforce_entry_limit(1)
      [element]
    end

    def append_element(elements, element)
      enforce_entry_limit(elements.length + 1)
      elements << element
    end

    private

    def convert_float(value)
      result = value.to_native.to_f
      return -0.0 if value.raw.start_with?("-") && result.zero?
      result
    end

    def enforce_entry_limit(count)
      return unless @limits.max_container_entries && count > @limits.max_container_entries
      raise LimitError.new("container exceeds max_container_entries", code: "maximum_container_entries_exceeded")
    end

    def validate_option!(allowed, value, name)
      return if allowed.include?(value)
      raise ArgumentError, "#{name} must be one of #{allowed.inspect}"
    end

    def deep_freeze(value)
      case value
      when Array
        value.each { |item| deep_freeze(item) }
      when Hash
        value.each { |key, item| deep_freeze(key); deep_freeze(item) }
      end
      value.freeze
    end

    def emit_lone_surrogate_warning(value)
      return unless value.code_units.any? { |unit| unit.between?(0xd800, 0xdfff) }
      @diagnostics.emit(
        code: "lone_surrogate_replaced",
        message: "lone surrogate was replaced with U+FFFD",
        byte_offset: 0,
        end_byte_offset: 0
      )
    end
  end
end
