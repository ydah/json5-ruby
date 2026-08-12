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
  spec.metadata["source_code_uri"] = spec.homepage
  spec.files = Dir[
    "LICENSE.txt",
    "README.md",
    "SECURITY.md",
    "NOTICE",
    "grammar/**/*.y",
    "lib/**/*.rb",
    "lib/json5/generated_parser.ibex.json",
    "docs/conformance-matrix.md",
    "docs/conformance-report.md",
    "tool/sources.yml",
    "tool/unicode/README.md",
    "tool/unicode/UNICODE-LICENSE.txt",
    "tool/unicode/checksums.txt"
  ]
  spec.require_paths = ["lib"]
  spec.add_development_dependency "ibex", "= 0.3.0"
end
