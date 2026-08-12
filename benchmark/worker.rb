#!/usr/bin/env ruby
# frozen_string_literal: true

require "digest"
require "json"
require "objspace"
require "optparse"
require "set"

options = {}
OptionParser.new do |parser|
  parser.on("--library-path=PATH") { |value| options[:library_path] = File.expand_path(value) }
  parser.on("--fixture=PATH") { |value| options[:fixture] = File.expand_path(value) }
  parser.on("--mode=MODE") { |value| options[:mode] = value }
  parser.on("--batch=N", Integer) { |value| options[:batch] = value }
  parser.parse!
end
abort "worker options are incomplete" unless %i[library_path fixture mode batch].all? { |name| options[name] }
abort "worker batch must be positive" unless options.fetch(:batch).positive?

protocol = $stdout.dup
protocol.sync = true
$stdout.reopen(File::NULL, "w")
$stderr.reopen(File::NULL, "w")
gc_stat = GC.method(:stat)
marshal_dump = Marshal.method(:dump)
memsize_of = ObjectSpace.method(:memsize_of)
reachable_objects = ObjectSpace.method(:reachable_objects_from)
json_generate = JSON.method(:generate)
protocol_write = protocol.method(:write)
[
  Method, Proc, Integer, Float, Array, Hash, String, Symbol, IO, BasicObject,
  Module, Class, Kernel, Enumerable, Process, GC, Marshal, ObjectSpace,
  Digest, Digest::SHA256, JSON
].each(&:freeze)

$LOAD_PATH.unshift(options.fetch(:library_path))
require "json5" unless options.fetch(:mode) == "stdlib_json"

operation = case options.fetch(:mode)
when "value"
  ->(source) { JSON5.parse(source, limits: JSON5::Limits.unbounded, diagnostics: :ignore) }
when "document"
  ->(source) { JSON5.parse_document(source, limits: JSON5::Limits.unbounded, diagnostics: :ignore) }
when "lexer"
  lambda do |source|
    input = JSON5::Input.new(source, limits: JSON5::Limits.unbounded)
    lexer = JSON5::Lexer.new(input, limits: JSON5::Limits.unbounded, diagnostics: :ignore)
    kinds = []
    loop do
      token = lexer.next_token
      kinds << token.kind
      break if token.kind == :EOF
    end
    kinds
  end
when "error"
  lambda do |source|
    begin
      JSON5.parse(source, limits: JSON5::Limits.unbounded, diagnostics: :ignore)
    rescue JSON5::Error => error
      [error.class.name, error.code, error.byte_offset, error.end_byte_offset]
    else
      abort "error benchmark source was accepted"
    end
  end
when "stdlib_json"
  ->(source) { JSON.parse(source) }
else
  abort "unknown worker mode"
end

source = File.binread(options.fetch(:fixture)).force_encoding(Encoding::UTF_8)
trivia_signature = lambda do |trivia|
  [trivia.kind, trivia.start_byte, trivia.end_byte, trivia.raw]
end
node_signature = lambda do |node|
  common = [
    node.type, node.start_byte, node.end_byte, node.raw,
    node.leading_trivia.map { |trivia| trivia_signature.call(trivia) },
    node.trailing_trivia.map { |trivia| trivia_signature.call(trivia) }
  ]
  details = case node
  when JSON5::StringNode
    [node.code_units.code_units, node.quote, node.escape_spans.map { |span| [span.start_byte, span.end_byte] }]
  when JSON5::NumberNode
    [node.classification, node.sign, node.lexeme]
  when JSON5::IdentifierNameNode
    [node.decoded_code_units.code_units]
  when JSON5::LiteralNode
    [node.value]
  when JSON5::MemberNode
    [
      node_signature.call(node.name), node_signature.call(node.value),
      node.colon_start_byte, node.colon_end_byte,
      node.colon_leading_trivia.map { |trivia| trivia_signature.call(trivia) }
    ]
  when JSON5::ObjectNode
    [node.members.map { |member| node_signature.call(member) }]
  when JSON5::ArrayNode
    [
      node.elements.map { |element| node_signature.call(element) },
      node.element_trailing_trivia.map do |items|
        items.map { |trivia| trivia_signature.call(trivia) }
      end
    ]
  else
    abort "unknown document node type: #{node.class}"
  end
  [common, details]
end
canonical_result = lambda do |value|
  next value unless options.fetch(:mode) == "document"

  [
    value.source,
    node_signature.call(value.root),
    value.diagnostics.map(&:to_h),
    value.trailing_trivia.map { |trivia| trivia_signature.call(trivia) }
  ]
end
measure = lambda do
  value = nil
  before = gc_stat.call(:total_allocated_objects)
  options.fetch(:batch).times { value = operation.call(source) }
  allocations = gc_stat.call(:total_allocated_objects) - before
  protocol_write.call("done\n")

  seen = Set.new
  queue = [value]
  retained = 0
  until queue.empty?
    object = queue.pop
    next if seen.include?(object.object_id) || object.is_a?(Class) || object.is_a?(Module)

    seen << object.object_id
    retained += memsize_of.call(object)
    reachable = reachable_objects.call(object)
    queue.concat(reachable) if reachable
  end
  serialized = marshal_dump.call(canonical_result.call(value))
  {
    "allocated_objects" => allocations,
    "retained_result_bytes" => retained,
    "serialized_result" => serialized.unpack1("H*")
  }
end

protocol_write.call(json_generate.call("status" => "ready") + "\n")
while (command = $stdin.gets)
  abort "unknown worker command" unless command.chomp == "measure"
  protocol_write.call(json_generate.call(measure.call) + "\n")
end
