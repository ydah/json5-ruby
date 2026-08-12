#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "etc"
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

abort "iterations must be positive" unless options[:iterations].positive?
abort "warmup must be non-negative" if options[:warmup].negative?

cpu_model = if File.readable?("/proc/cpuinfo")
              File.foreach("/proc/cpuinfo").find { |line| line.start_with?("model name", "Hardware") }
                &.split(":", 2)&.last&.strip
            elsif File.executable?("/usr/sbin/sysctl")
              IO.popen(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"], err: File::NULL, &:read).strip
            end
cpu_model = RbConfig::CONFIG.fetch("host_cpu") if cpu_model.nil? || cpu_model.empty?

source = File.binread(options[:fixture]).force_encoding(Encoding::UTF_8)
options[:warmup].times { JSON5.parse(source, limits: JSON5::Limits.unbounded) }
samples = []
allocations = []
checksums = []
options[:iterations].times do
  before = GC.stat[:total_allocated_objects]
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  value = JSON5.parse(source, limits: JSON5::Limits.unbounded)
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  samples << elapsed
  allocations << GC.stat[:total_allocated_objects] - before
  checksums << Digest::SHA256.hexdigest(Marshal.dump(value))
end
abort "parser result changed between benchmark iterations" unless checksums.uniq.length == 1

result = {
  ruby: RUBY_DESCRIPTION,
  engine: RbConfig::CONFIG["ruby_version"],
  platform: RUBY_PLATFORM,
  host_os: RbConfig::CONFIG.fetch("host_os"),
  host_cpu: RbConfig::CONFIG.fetch("host_cpu"),
  cpu_model: cpu_model,
  hostname: Etc.uname.fetch(:nodename),
  compiler: RbConfig::CONFIG.fetch("CC_VERSION_MESSAGE", "unknown").lines.first.to_s.strip,
  yjit: defined?(RubyVM::YJIT) ? RubyVM::YJIT.enabled? : false,
  environment: {
    "rubyopt" => ENV.fetch("RUBYOPT", ""),
    "malloc_conf" => ENV.fetch("MALLOC_CONF", ""),
    "benchmark_profile" => ENV.fetch("JSON5_BENCHMARK_PROFILE", "default")
  },
  fixture: File.basename(options[:fixture]),
  fixture_sha256: Digest::SHA256.hexdigest(source),
  bytes: source.bytesize,
  iterations: options[:iterations],
  warmup: options[:warmup],
  samples_seconds: samples,
  median_seconds: samples.sort[samples.length / 2],
  p95_seconds: samples.sort[[(samples.length * 0.95).ceil - 1, 0].max],
  allocated_objects: allocations,
  median_allocated_objects: allocations.sort[allocations.length / 2],
  checksum: checksums.first
}
json = JSON.pretty_generate(result)
if options[:output]
  File.write(options[:output], json + "\n")
else
  puts json
end
