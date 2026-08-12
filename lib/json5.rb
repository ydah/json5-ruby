# frozen_string_literal: true

require_relative "json5/version"
require_relative "json5/errors"
require_relative "json5/limits"
require_relative "json5/diagnostic"
require_relative "json5/ecma_string"
require_relative "json5/number_value"
require_relative "json5/object_value"
require_relative "json5/input"
require_relative "json5/line_map"
require_relative "json5/token"
require_relative "json5/public_token_names"
require_relative "json5/ascii_classification"
require_relative "json5/unicode_tables"
require_relative "json5/lexer"
require_relative "json5/ruby_value_builder"
require_relative "json5/document"
require_relative "json5/document_nodes"
require_relative "json5/document_parser"
require_relative "json5/generated_parser"
require_relative "json5/parser"

module JSON5
  private_constant :GeneratedParser

  module_function

  def parse(source, **options)
    Parser.parse(source, **options)
  end

  def load(io, **options)
    Parser.load(io, **options)
  end

  def valid?(source, **options)
    parse(source, **options)
    true
  rescue JSON5::Error
    false
  end

  def parse_document(source, **options)
    Parser.parse_document(source, **options)
  end
end
