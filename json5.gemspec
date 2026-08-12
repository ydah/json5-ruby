# frozen_string_literal: true

require_relative "lib/json5/version"

Gem::Specification.new do |spec|
  spec.name = "json5-ruby"
  spec.version = JSON5::VERSION
  spec.authors = ["Yudai Takada"]
  spec.email = ["t.yudai92@gmail.com"]
  spec.summary = "A Pure Ruby JSON5 parser"
  spec.description = "A strict JSON5 1.0.0 parser implemented in Pure Ruby."
  spec.homepage = "https://github.com/ydah/json5"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "#{spec.homepage}/tree/v#{spec.version}"
  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.files = %w[
    LICENSE.txt README.md SECURITY.md NOTICE grammar/json5.y
    lib/json5.rb lib/json5/ascii_classification.rb lib/json5/diagnostic.rb
    lib/json5/document.rb lib/json5/document_nodes.rb lib/json5/document_parser.rb
    lib/json5/ecma_string.rb lib/json5/errors.rb lib/json5/generated_parser.ibex.json
    lib/json5/generated_parser.rb lib/json5/input.rb lib/json5/lexer.rb
    lib/json5/limits.rb lib/json5/line_map.rb lib/json5/number_value.rb
    lib/json5/object_value.rb lib/json5/parser.rb lib/json5/public_token_names.rb
    lib/json5/ruby_value_builder.rb lib/json5/token.rb lib/json5/unicode_tables.rb
    lib/json5/version.rb docs/conformance-matrix.md docs/conformance-report.md
    tool/sources.yml tool/unicode/README.md tool/unicode/UNICODE-LICENSE.txt
    tool/unicode/checksums.txt
  ]
  spec.require_paths = ["lib"]
  spec.add_development_dependency "ibex", "= 0.3.0"
end
