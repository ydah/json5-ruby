# frozen_string_literal: true

module JSON5
  class RubyValueBuilder
    VALID_DUPLICATE_POLICIES = %i[last first error preserve].freeze
    VALID_NUMBER_MODES = %i[native float lexeme].freeze
    VALID_STRING_MODES = %i[ruby code_units].freeze

    def initialize(number_mode: :native, string_mode: :ruby, lone_surrogate: :error,
                   duplicate_keys: :last, limits: Limits.default, diagnostics: nil,
                   warn_duplicate_keys: false, freeze_values: false, source: nil, filename: nil)
      validate_option!(VALID_NUMBER_MODES, number_mode, :number_mode)
      validate_option!(VALID_STRING_MODES, string_mode, :string_mode)
      validate_option!(%i[error replace], lone_surrogate, :lone_surrogate)
      validate_option!(VALID_DUPLICATE_POLICIES, duplicate_keys, :duplicate_keys)
      unless warn_duplicate_keys == true || warn_duplicate_keys == false
        raise ArgumentError, "warn_duplicate_keys must be true or false"
      end
      @number_mode = number_mode
      @string_mode = string_mode
      @lone_surrogate = lone_surrogate
      @duplicate_keys = duplicate_keys
      @limits = limits
      @diagnostics = DiagnosticSink.build(diagnostics, filename: filename)
      @warn_duplicate_keys = warn_duplicate_keys
      @freeze_values = freeze_values
      @source = source
      @filename = filename
      @value_tokens = {}
      @key_tokens = {}
    end

    def observe_token(token)
      @last_token = token
      value = token.value
      @value_tokens[value.object_id] = token if value
    end

    def string(value)
      token = take_value_token(value)
      result = case @string_mode
      when :code_units
        value
      else
        emit_lone_surrogate_warning(value, token) if @lone_surrogate == :replace
        value.to_utf8(lone_surrogate: @lone_surrogate)
      end
      @freeze_values ? deep_freeze(result) : result
    rescue ConversionError => error
      raise contextual_error(error, token)
    end

    def number(value)
      token = take_value_token(value)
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
    rescue JSON5::Error => error
      raise contextual_error(error, token)
    end

    def literal(value, result)
      take_value_token(value)
      result
    end

    def member_name(value)
      token = take_value_token(value)
      if @string_mode == :code_units
        key = value.is_a?(ECMAString) ? value : ECMAString.new(value.raw.codepoints)
        remember_key(key, token)
        return key
      end
      raw = value.is_a?(NumberValue) ? value.raw : value
      if raw.is_a?(String)
        key = raw.to_s.dup.freeze
        remember_key(key, token)
        return key
      end

      begin
        key = value.to_utf8(lone_surrogate: :error).freeze
        remember_key(key, token)
        key
      rescue ConversionError => error
        if @duplicate_keys == :preserve
          remember_key(value, token)
          return value
        end
        raise contextual_error(ConversionError.new(
          "lone surrogate cannot be used as a Ruby Hash key",
          code: "lone_surrogate_key"
        ), token)
      end
    end

    def object(members, *_punctuation)
      enforce_entry_limit(members.length)
      if @duplicate_keys == :preserve
        members.each { |key, _value| @key_tokens.delete(key.object_id) }
        return ObjectValue.new(members)
      end

      result = {}
      members.each do |key, value|
        token = @key_tokens.delete(key.object_id)
        if result.key?(key)
          emit_duplicate_key_warning(token) if @warn_duplicate_keys && %i[last first].include?(@duplicate_keys)
          case @duplicate_keys
          when :first
            next
          when :error
            raise contextual_error(DuplicateKeyError.new("duplicate object member name", code: "duplicate_key"), token)
          end
        end
        result[key] = value
      end
      @freeze_values ? deep_freeze(result) : result
    end

    def member(name, _colon, value)
      [name, value]
    end

    def member_list(member)
      enforce_entry_limit(1)
      [member]
    end

    def append_member(members, member, _comma = nil)
      enforce_entry_limit(members.length + 1)
      members << member
    end

    def array(values, *_punctuation)
      enforce_entry_limit(values.length)
      result = values
      @freeze_values ? deep_freeze(result) : result
    end

    def element_list(element)
      enforce_entry_limit(1)
      [element]
    end

    def append_element(elements, element, _comma = nil)
      enforce_entry_limit(elements.length + 1)
      elements << element
    end

    private

    def convert_float(value)
      result = value.to_f
      return -0.0 if value.raw.start_with?("-") && result.zero?
      result
    end

    def enforce_entry_limit(count)
      return unless @limits.max_container_entries && count > @limits.max_container_entries
      raise contextual_error(
        LimitError.new("container exceeds max_container_entries", code: "maximum_container_entries_exceeded"),
        @last_token
      )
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

    def emit_lone_surrogate_warning(value, token)
      return unless value.lone_surrogate?

      @diagnostics.emit(
        code: "lone_surrogate_replaced",
        message: "lone surrogate was replaced with U+FFFD",
        byte_offset: token&.start_byte || 0,
        end_byte_offset: token&.end_byte || 0,
        line: token&.line,
        column: token&.column
      )
    end

    def emit_duplicate_key_warning(token)
      @diagnostics.emit(
        code: "duplicate_key",
        message: "duplicate object member name",
        byte_offset: token&.start_byte || 0,
        end_byte_offset: token&.end_byte || 0,
        line: token&.line,
        column: token&.column
      )
    end

    def take_value_token(value)
      @value_tokens.delete(value.object_id)
    end

    def remember_key(key, token)
      @key_tokens[key.object_id] = token if token
    end

    def contextual_error(error, token)
      return error unless token

      error.with_context(
        filename: error.filename || @filename,
        byte_offset: error.byte_offset || token.start_byte,
        end_byte_offset: error.end_byte_offset || token.end_byte,
        line: error.line || token.line,
        column: error.column || token.column,
        excerpt: error.excerpt || excerpt_at(token.start_byte)
      )
    end

    def excerpt_at(byte_offset, radius: 40)
      return nil unless @source

      start_byte = [byte_offset - radius, 0].max
      finish_byte = [byte_offset + radius, @source.bytesize].min
      @source.byteslice(start_byte...finish_byte)&.scrub
    end
  end
end
