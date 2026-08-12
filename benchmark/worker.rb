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

def run_worker(options)
protocol = $stdout.dup
protocol.sync = true
$stdout.reopen(File::NULL, "w")
$stderr.reopen(File::NULL, "w")
if ENV["JSON5_BENCHMARK_PROFILE"] == "stable-ephemeral-self-hosted"
  expected_environment = {
    "JSON5_BENCHMARK_PROFILE" => "stable-ephemeral-self-hosted",
    "LANG" => "C.UTF-8", "LC_ALL" => "C.UTF-8", "MALLOC_CONF" => "", "RUBYOPT" => "", "TZ" => "UTC",
    "RUBY_GC_HEAP_GROWTH_FACTOR" => "1.1", "RUBY_GC_HEAP_GROWTH_MAX_SLOTS" => "10000"
  }
  abort "stable benchmark worker environment is not the fixed allowlist" unless ENV.to_h == expected_environment
end
source = File.binread(options.fetch(:fixture)).force_encoding(Encoding::UTF_8).freeze
abort "benchmark fixture must not be empty" if source.empty?
fixture_sha256 = Digest::SHA256.hexdigest(source).freeze
session = JSON.parse($stdin.gets || "")
session_nonce = session.fetch("session_nonce")
abort "worker session nonce is invalid" unless session_nonce.is_a?(String) && session_nonce.match?(/\A[0-9a-f]{64}\z/)
gc_stat = GC.method(:stat)
gc_start = GC.method(:start)
marshal_dump = Marshal.method(:dump)
object_space_module = ObjectSpace
memsize_of = object_space_module.method(:memsize_of)
reachable_objects = object_space_module.method(:reachable_objects_from)
json_generate = JSON.method(:generate)
protocol_write = protocol.method(:write)
[
  Method, Proc, Integer, Float, Array, Hash, String, Symbol, IO, Thread, BasicObject,
  Module, Class, Kernel, Enumerable, Process, GC, Marshal, ObjectSpace,
  Digest, Digest::SHA256, JSON
].each(&:freeze)
Object.send(:remove_const, :ObjectSpace)
if ENV["JSON5_BENCHMARK_PROFILE"] == "stable-ephemeral-self-hosted"
  Process.setrlimit(Process::RLIMIT_NPROC, 0, 0)
end

$LOAD_PATH.unshift(options.fetch(:library_path))
threads_before_load = Thread.list.map(&:object_id).sort.freeze
require "json5" unless options.fetch(:mode) == "stdlib_json"
abort "candidate code created a background thread while loading" unless
  Thread.list.map(&:object_id).sort == threads_before_load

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
measure = lambda do |nonce, capture_retained|
  value = nil
  before = gc_stat.call(:total_allocated_objects)
  options.fetch(:batch).times { value = operation.call(source) }
  allocations = gc_stat.call(:total_allocated_objects) - before
  abort "candidate code created a background thread while measuring" unless
    Thread.list.map(&:object_id).sort == threads_before_load
  protocol_write.call("done #{nonce}\n")

  retained = nil
  if capture_retained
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
  end
  serialized = marshal_dump.call(canonical_result.call(value))
  {
    "nonce" => nonce,
    "allocated_objects" => allocations,
    "retained_result_bytes" => retained,
    "serialized_result" => serialized.unpack1("H*")
  }
end

protocol_write.call(
  json_generate.call("status" => "ready", "fixture_sha256" => fixture_sha256, "session_nonce" => session_nonce) + "\n"
)
while (command = $stdin.gets)
  match = /\Ameasure ([0-9a-f]{64}) (retain|skip)\n\z/.match(command)
  abort "unknown worker command" unless match
  result = measure.call(match[1], match[2] == "retain")
  gc_start.call(full_mark: true, immediate_sweep: true)
  protocol_write.call(json_generate.call(result) + "\n")
end
end

run_worker(options)
