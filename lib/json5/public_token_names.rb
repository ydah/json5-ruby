# frozen_string_literal: true

module JSON5
  module PublicTokenNames
    VALUE_TOKENS = ["STRING", "NUMBER", "TRUE", "FALSE", "NULL", "INFINITY", "NAN", "'{'", "'['"].freeze
    MEMBER_NAME_TOKENS = %w[STRING IDENTIFIER_NAME TRUE FALSE NULL INFINITY NAN].freeze
    NAMES = {
      "$eof" => "end of input",
      "EOF" => "end of input",
      "STRING" => "string",
      "NUMBER" => "number",
      "IDENTIFIER_NAME" => "identifier",
      "TRUE" => "true",
      "FALSE" => "false",
      "NULL" => "null",
      "INFINITY" => "Infinity",
      "NAN" => "NaN"
    }.freeze

    module_function

    def name(token_name)
      internal_name = token_name.to_s
      return NAMES.fetch(internal_name) if NAMES.key?(internal_name)
      return internal_name[1...-1] if internal_name.start_with?("'") && internal_name.end_with?("'")

      internal_name.downcase.tr("_", " ")
    end

    def expected(token_names)
      remaining = Array(token_names).map(&:to_s)
      public_names = []
      if (VALUE_TOKENS - remaining).empty?
        public_names << "value"
        remaining -= VALUE_TOKENS
      elsif (MEMBER_NAME_TOKENS - remaining).empty?
        public_names << "member name"
        remaining -= MEMBER_NAME_TOKENS
      end
      public_names.concat(remaining.map { |token_name| name(token_name) }).uniq.freeze
    end
  end
end
