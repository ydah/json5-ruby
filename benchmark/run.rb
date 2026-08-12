#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "etc"
require "open3"
require "optparse"
require "rbconfig"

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
expected_library_path = File.join(source_root, "lib")
abort "library path must be the checkout lib directory" unless
  File.realpath(options.fetch(:library_path)) == File.realpath(expected_library_path)
revision, revision_status = Open3.capture2("git", "-C", source_root, "rev-parse", "HEAD")
abort "source revision is unavailable" unless revision_status.success?
actual_revision = revision.strip
options[:source_revision] ||= actual_revision
abort "source revision does not match the measured library" unless options.fetch(:source_revision) == actual_revision
status_output, status_error, clean_status = Open3.capture3(
  "git", "-C", source_root, "status", "--porcelain=v1", "--untracked-files=all"
)
abort "cannot inspect measured checkout: #{status_error}" unless clean_status.success?
abort "measured checkout has uncommitted files" unless status_output.empty?
tracked_output, tracked_status = Open3.capture2("git", "-C", source_root, "ls-files", "-z")
abort "cannot enumerate measured checkout" unless tracked_status.success?
tracked_files = tracked_output.split("\0").to_h { |path| [File.expand_path(path, source_root), true] }
git_metadata = File.join(source_root, ".git")
actual_files = Dir.glob(File.join(source_root, "**/*"), File::FNM_DOTMATCH).select do |path|
  next false if path == git_metadata || path.start_with?("#{git_metadata}#{File::SEPARATOR}")

  File.file?(path) || File.symlink?(path)
end
abort "measured checkout contains untracked, ignored, or symlinked files" unless
  actual_files.all? { |path| tracked_files.key?(File.expand_path(path)) && !File.symlink?(path) }

clock_gettime = Process.method(:clock_gettime)
monotonic_clock = Process::CLOCK_MONOTONIC
sha256 = Digest::SHA256.method(:hexdigest)

cpu_model = if File.readable?("/proc/cpuinfo")
              File.foreach("/proc/cpuinfo").find { |line| line.start_with?("model name", "Hardware") }
                &.split(":", 2)&.last&.strip
            elsif File.executable?("/usr/sbin/sysctl")
              IO.popen(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"], err: File::NULL, &:read).strip
            end
cpu_model = RbConfig::CONFIG.fetch("host_cpu") if cpu_model.nil? || cpu_model.empty?

source = File.binread(options[:fixture]).force_encoding(Encoding::UTF_8)
abort "benchmark fixture must not be empty" if source.empty?
samples = []
allocations = []
checksums = []
retained_result_bytes = nil
worker = File.join(__dir__, "worker.rb")
worker_command = [
  RbConfig.ruby, worker,
  "--library-path=#{options.fetch(:library_path)}",
  "--fixture=#{options.fetch(:fixture)}",
  "--mode=#{options.fetch(:mode)}",
  "--batch=#{options.fetch(:batch)}"
]
Open3.popen3(*worker_command) do |stdin, stdout, stderr, wait_thread|
  ready_line = stdout.gets
  abort "benchmark worker did not start: #{stderr.read}" unless ready_line
  ready = JSON.parse(ready_line)
  abort "benchmark worker protocol mismatch" unless ready == { "status" => "ready" }

  (options.fetch(:warmup) + options.fetch(:iterations)).times do |index|
    started = clock_gettime.call(monotonic_clock)
    stdin.puts("measure")
    stdin.flush
    completion_line = stdout.gets
    elapsed = clock_gettime.call(monotonic_clock) - started
    abort "benchmark worker protocol mismatch" unless completion_line == "done\n"
    response_line = stdout.gets
    abort "benchmark worker stopped early: #{stderr.read}" unless response_line
    response = JSON.parse(response_line)
    next if index < options.fetch(:warmup)

    allocation = response.fetch("allocated_objects")
    retained = response.fetch("retained_result_bytes")
    checksum = response.fetch("checksum")
    abort "benchmark worker returned invalid allocations" unless allocation.is_a?(Integer) && allocation >= 0
    abort "benchmark worker returned invalid retained size" unless retained.is_a?(Integer) && retained >= 0
    abort "benchmark worker returned invalid checksum" unless checksum.match?(/\A[0-9a-f]{64}\z/)
    samples << elapsed
    allocations << allocation
    checksums << checksum
    retained_result_bytes ||= retained
  end
  stdin.close
  worker_status = wait_thread.value
  abort "benchmark worker failed: #{stderr.read}" unless worker_status.success?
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
