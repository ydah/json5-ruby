#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "etc"
require "open3"
require "optparse"
require "objspace"
require "rbconfig"
require "set"

options = {
  iterations: 5,
  warmup: 1,
  output: nil,
  fixture: File.expand_path("fixtures/sample.json5", __dir__),
  library_path: File.expand_path("../lib", __dir__),
  source_revision: nil,
  mode: "value",
  batch: 1
}
OptionParser.new do |parser|
  parser.on("--iterations=N", Integer) { |value| options[:iterations] = value }
  parser.on("--warmup=N", Integer) { |value| options[:warmup] = value }
  parser.on("--output=PATH") { |value| options[:output] = value }
  parser.on("--fixture=PATH") { |value| options[:fixture] = value }
  parser.on("--library-path=PATH") { |value| options[:library_path] = File.expand_path(value) }
  parser.on("--source-revision=SHA") { |value| options[:source_revision] = value }
  parser.on("--mode=MODE") { |value| options[:mode] = value }
  parser.on("--batch=N", Integer) { |value| options[:batch] = value }
  parser.parse!
end

abort "iterations must be positive" unless options[:iterations].positive?
abort "warmup must be non-negative" if options[:warmup].negative?
abort "batch must be positive" unless options[:batch].positive?
abort "unknown benchmark mode" unless %w[value lexer document error stdlib_json].include?(options[:mode])
if options[:source_revision]
  abort "source revision must be a full Git SHA" unless options.fetch(:source_revision).match?(/\A[0-9a-f]{40}\z/)
end
source_root = File.expand_path("..", options.fetch(:library_path))
revision, revision_status = Open3.capture2("git", "-C", source_root, "rev-parse", "HEAD")
abort "source revision is unavailable" unless revision_status.success?
actual_revision = revision.strip
options[:source_revision] ||= actual_revision
abort "source revision does not match the measured library" unless options.fetch(:source_revision) == actual_revision

clock_gettime = Process.method(:clock_gettime)
monotonic_clock = Process::CLOCK_MONOTONIC
gc_stat = GC.method(:stat)
sha256 = Digest::SHA256.method(:hexdigest)
marshal_dump = Marshal.method(:dump)
memsize_of = ObjectSpace.method(:memsize_of)
reachable_objects = ObjectSpace.method(:reachable_objects_from)
deep_memsize = lambda do |root_object|
  seen = Set.new
  queue = [root_object]
  total = 0
  until queue.empty?
    object = queue.pop
    next if seen.include?(object.object_id) || object.is_a?(Class) || object.is_a?(Module)

    seen << object.object_id
    total += memsize_of.call(object)
    reachable = reachable_objects.call(object)
    queue.concat(reachable) if reachable
  end
  total
end
$LOAD_PATH.unshift(options.fetch(:library_path))
require "json5"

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
end
measure = lambda do |source|
  value = nil
  options.fetch(:batch).times { value = operation.call(source) }
  value
end

cpu_model = if File.readable?("/proc/cpuinfo")
              File.foreach("/proc/cpuinfo").find { |line| line.start_with?("model name", "Hardware") }
                &.split(":", 2)&.last&.strip
            elsif File.executable?("/usr/sbin/sysctl")
              IO.popen(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"], err: File::NULL, &:read).strip
            end
cpu_model = RbConfig::CONFIG.fetch("host_cpu") if cpu_model.nil? || cpu_model.empty?

source = File.binread(options[:fixture]).force_encoding(Encoding::UTF_8)
abort "benchmark fixture must not be empty" if source.empty?
options[:warmup].times { measure.call(source) }
samples = []
allocations = []
checksums = []
retained_result_bytes = nil
options[:iterations].times do
  before = gc_stat.call(:total_allocated_objects)
  started = clock_gettime.call(monotonic_clock)
  value = measure.call(source)
  elapsed = clock_gettime.call(monotonic_clock) - started
  samples << elapsed
  allocations << gc_stat.call(:total_allocated_objects) - before
  checksums << sha256.call(marshal_dump.call(value))
  retained_result_bytes ||= deep_memsize.call(value)
end
abort "parser result changed between benchmark iterations" unless checksums.uniq.length == 1

result = {
  ruby: RUBY_DESCRIPTION,
  engine: RbConfig::CONFIG["ruby_version"],
  source_revision: options.fetch(:source_revision),
  platform: RUBY_PLATFORM,
  host_os: RbConfig::CONFIG.fetch("host_os"),
  host_cpu: RbConfig::CONFIG.fetch("host_cpu"),
  cpu_model: cpu_model,
  hostname: Etc.uname.fetch(:nodename),
  compiler: RbConfig::CONFIG.fetch("CC_VERSION_MESSAGE", "unknown").lines.first.to_s.strip,
  yjit: defined?(RubyVM::YJIT) ? RubyVM::YJIT.enabled? : false,
  environment: ENV.keys.select do |name|
    name == "RUBYOPT" || name == "MALLOC_CONF" ||
      name.start_with?("RUBY_GC_", "RUBY_YJIT_", "JSON5_BENCHMARK_")
  end.sort.to_h { |name| [name.downcase, ENV.fetch(name)] }.merge(
    "rubyopt" => ENV.fetch("RUBYOPT", ""),
    "malloc_conf" => ENV.fetch("MALLOC_CONF", ""),
    "json5_benchmark_profile" => ENV.fetch("JSON5_BENCHMARK_PROFILE", "default")
  ).sort.to_h,
  fixture: File.basename(options[:fixture]),
  mode: options.fetch(:mode),
  fixture_sha256: sha256.call(source),
  bytes: source.bytesize,
  batch: options.fetch(:batch),
  processed_bytes_per_sample: source.bytesize * options.fetch(:batch),
  iterations: options[:iterations],
  warmup: options[:warmup],
  samples_seconds: samples,
  median_seconds: samples.sort[samples.length / 2],
  p95_seconds: samples.sort[[(samples.length * 0.95).ceil - 1, 0].max],
  allocated_objects: allocations,
  median_allocated_objects: allocations.sort[allocations.length / 2],
  allocated_objects_per_kib: allocations.sort[allocations.length / 2] /
    (source.bytesize * options.fetch(:batch) / 1024.0),
  retained_result_bytes: retained_result_bytes,
  megabytes_per_second: (source.bytesize * options.fetch(:batch) / 1_000_000.0) /
    samples.sort[samples.length / 2],
  nanoseconds_per_byte: samples.sort[samples.length / 2] * 1_000_000_000.0 /
    (source.bytesize * options.fetch(:batch)),
  documents_per_second: options.fetch(:batch) / samples.sort[samples.length / 2],
  checksum: checksums.first
}
json = JSON.pretty_generate(result)
if options[:output]
  File.write(options[:output], json + "\n")
else
  puts json
end
