#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "optparse"
require "rbconfig"
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "json5"

options = { iterations: 5, warmup: 1, output: nil, fixture: File.expand_path("fixtures/sample.json5", __dir__) }
OptionParser.new do |parser|
  parser.on("--iterations=N", Integer) { |value| options[:iterations] = value }
  parser.on("--warmup=N", Integer) { |value| options[:warmup] = value }
  parser.on("--output=PATH") { |value| options[:output] = value }
  parser.on("--fixture=PATH") { |value| options[:fixture] = value }
  parser.parse!
end

source = File.binread(options[:fixture]).force_encoding(Encoding::UTF_8)
options[:warmup].times { JSON5.parse(source, limits: JSON5::Limits.unbounded) }
samples = []
allocations = []
checksum = 0
options[:iterations].times do
  before = GC.stat[:total_allocated_objects]
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  options[:iterations].positive? && JSON5.parse(source, limits: JSON5::Limits.unbounded).tap { |value| checksum ^= value.hash }
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  samples << elapsed
  allocations << GC.stat[:total_allocated_objects] - before
end

result = {
  ruby: RUBY_DESCRIPTION,
  engine: RbConfig::CONFIG["ruby_version"],
  fixture: File.basename(options[:fixture]),
  fixture_sha256: Digest::SHA256.hexdigest(source),
  bytes: source.bytesize,
  iterations: options[:iterations],
  samples_seconds: samples,
  median_seconds: samples.sort[samples.length / 2],
  p95_seconds: samples.sort[[(samples.length * 0.95).ceil - 1, 0].max],
  allocated_objects: allocations,
  median_allocated_objects: allocations.sort[allocations.length / 2],
  checksum: checksum
}
json = JSON.pretty_generate(result)
if options[:output]
  File.write(options[:output], json + "\n")
else
  puts json
end
