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

gc_stat = GC.method(:stat)
marshal_dump = Marshal.method(:dump)
memsize_of = ObjectSpace.method(:memsize_of)
reachable_objects = ObjectSpace.method(:reachable_objects_from)
json_generate = JSON.method(:generate)
stdout_write = $stdout.method(:write)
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
measure = lambda do
  value = nil
  before = gc_stat.call(:total_allocated_objects)
  options.fetch(:batch).times { value = operation.call(source) }
  allocations = gc_stat.call(:total_allocated_objects) - before
  stdout_write.call("done\n")
  $stdout.flush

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
  serialized = marshal_dump.call(value)
  {
    "allocated_objects" => allocations,
    "retained_result_bytes" => retained,
    "serialized_result" => serialized.unpack1("H*")
  }
end

stdout_write.call(json_generate.call("status" => "ready") + "\n")
$stdout.flush
while (command = $stdin.gets)
  abort "unknown worker command" unless command.chomp == "measure"
  stdout_write.call(json_generate.call(measure.call) + "\n")
  $stdout.flush
end
