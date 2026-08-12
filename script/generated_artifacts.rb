# frozen_string_literal: true

require "digest"
require "json"

module GeneratedArtifacts
  module_function

  def canonicalize(content, root:, replacements: {})
    replacements.merge("#{root}/" => "").sort_by { |path, _replacement| -path.bytesize }.each do |path, replacement|
      content = content.gsub(path, replacement)
    end
    content
  end

  def canonicalize_manifest(content, root:, parser_source:, replacements: {})
    document = JSON.parse(canonicalize(content, root: root, replacements: replacements))
    input = document.fetch("input")
    input["sha256"] = input_digest(input.fetch("files"))
    parser = document.fetch("artifacts").find { |artifact| artifact.fetch("kind") == "parser" }
    parser["sha256"] = Digest::SHA256.hexdigest(parser_source)
    parser["bytesize"] = parser_source.bytesize
    "#{JSON.pretty_generate(document)}\n"
  end

  def input_digest(files)
    digest = Digest::SHA256.new
    files.each do |file|
      digest << file.fetch("path") << "\0" << file.fetch("sha256") << "\0" << file.fetch("bytesize").to_s << "\0"
    end
    digest.hexdigest
  end

  def write_canonical(path, content)
    File.write(path, content)
  end
end
