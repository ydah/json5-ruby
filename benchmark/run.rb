#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "etc"
require "open3"
require "optparse"
require "rbconfig"
require "securerandom"
require_relative "../script/git_tree_verifier"

STABLE_PROFILE = "stable-ephemeral-self-hosted"
STABLE_SANDBOX = "/usr/bin/bwrap"
WORKER_START_TIMEOUT_SECONDS = Integer(ENV.fetch("JSON5_BENCHMARK_START_TIMEOUT_SECONDS", "10"), 10)
MEASUREMENT_TIMEOUT_SECONDS = Integer(ENV.fetch("JSON5_BENCHMARK_MEASUREMENT_TIMEOUT_SECONDS", "120"), 10)
MAX_PROTOCOL_LINE_BYTES = 64 * 1024 * 1024

class BenchmarkWorkerError < StandardError; end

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
abort "worker start timeout must be positive" unless WORKER_START_TIMEOUT_SECONDS.positive?
abort "measurement timeout must be positive" unless MEASUREMENT_TIMEOUT_SECONDS.positive?
abort "unknown benchmark mode" unless %w[value lexer document error stdlib_json].include?(options[:mode])
if options[:source_revision]
  abort "source revision must be a full Git SHA" unless options.fetch(:source_revision).match?(/\A[0-9a-f]{40}\z/)
end
begin
harness_root = File.expand_path("..", __dir__)
source_root = File.realpath(File.expand_path("..", options.fetch(:library_path)))
expected_library_path = File.join(source_root, "lib")
abort "library path must be the checkout lib directory" unless
  File.realpath(options.fetch(:library_path)) == File.realpath(expected_library_path)
actual_revision = GitTreeVerifier.resolve(source_root)
options[:source_revision] ||= actual_revision
abort "source revision does not match the measured library" unless options.fetch(:source_revision) == actual_revision
GitTreeVerifier.verify!(source_root, revision: options.fetch(:source_revision), reject_extra_files: true)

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
fixture_path = File.realpath(options.fetch(:fixture))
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
worker_environment = {
  "LANG" => "C.UTF-8",
  "LC_ALL" => "C.UTF-8",
  "TZ" => "UTC",
  "RUBYOPT" => "",
  "MALLOC_CONF" => "",
  "RUBY_GC_HEAP_GROWTH_FACTOR" => "1.1",
  "RUBY_GC_HEAP_GROWTH_MAX_SLOTS" => "10000",
  "JSON5_BENCHMARK_PROFILE" => ENV.fetch("JSON5_BENCHMARK_PROFILE", "default")
}
if ENV["JSON5_BENCHMARK_PROFILE"] == STABLE_PROFILE &&
    ENV.keys.any? { |name| name.start_with?("JSON5_BENCHMARK_") && name != "JSON5_BENCHMARK_PROFILE" }
  abort "stable benchmark profile does not permit benchmark environment overrides"
end
sandbox_metadata = { "type" => "none", "version" => "none" }
if ENV["JSON5_BENCHMARK_PROFILE"] == STABLE_PROFILE
  abort "stable benchmark sandbox requires Linux" unless RbConfig::CONFIG.fetch("host_os").include?("linux")
  abort "stable benchmark sandbox requires #{STABLE_SANDBOX}" unless File.executable?(STABLE_SANDBOX)
  ruby = File.realpath(RbConfig.ruby)
  hosted_ruby_root = "/opt/hostedtoolcache"
  abort "stable benchmark sandbox requires the pinned hosted Ruby toolcache" unless
    ruby.start_with?("#{hosted_ruby_root}/") && File.directory?(hosted_ruby_root)
  sandbox_version, sandbox_error, sandbox_status = Open3.capture3(STABLE_SANDBOX, "--version")
  abort "stable benchmark sandbox version failed: #{sandbox_error}" unless sandbox_status.success?
  sandbox_version = sandbox_version.strip
  abort "stable benchmark sandbox version is invalid" unless sandbox_version.start_with?("bubblewrap ")
  sandbox_metadata = { "type" => "bubblewrap", "version" => sandbox_version }

  sandbox_worker = "/sandbox/harness/benchmark/worker.rb"
  worker_command = [
    STABLE_SANDBOX,
    "--die-with-parent", "--new-session", "--unshare-all", "--cap-drop", "ALL",
    "--clearenv",
    "--setenv", "LANG", worker_environment.fetch("LANG"),
    "--setenv", "LC_ALL", worker_environment.fetch("LC_ALL"),
    "--setenv", "TZ", worker_environment.fetch("TZ"),
    "--setenv", "RUBYOPT", worker_environment.fetch("RUBYOPT"),
    "--setenv", "MALLOC_CONF", worker_environment.fetch("MALLOC_CONF"),
    "--setenv", "RUBY_GC_HEAP_GROWTH_FACTOR", worker_environment.fetch("RUBY_GC_HEAP_GROWTH_FACTOR"),
    "--setenv", "RUBY_GC_HEAP_GROWTH_MAX_SLOTS", worker_environment.fetch("RUBY_GC_HEAP_GROWTH_MAX_SLOTS"),
    "--setenv", "JSON5_BENCHMARK_PROFILE", STABLE_PROFILE,
    "--ro-bind", "/usr", "/usr",
    "--symlink", "usr/bin", "/bin",
    "--symlink", "usr/sbin", "/sbin",
    "--symlink", "usr/lib", "/lib",
    "--symlink", "usr/lib64", "/lib64",
    "--dir", "/etc",
    "--ro-bind", "/etc/ld.so.cache", "/etc/ld.so.cache",
    "--ro-bind", "/etc/localtime", "/etc/localtime",
    "--dir", "/opt",
    "--ro-bind", hosted_ruby_root, hosted_ruby_root,
    "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
    "--dir", "/sandbox",
    "--ro-bind", harness_root, "/sandbox/harness",
    "--ro-bind", source_root, "/sandbox/source",
    "--ro-bind", fixture_path, "/sandbox/fixture.json5",
    "--chdir", "/sandbox/source",
    "--uid", "65534", "--gid", "65534",
    "--",
    ruby, sandbox_worker,
    "--library-path=/sandbox/source/lib",
    "--fixture=/sandbox/fixture.json5",
    "--mode=#{options.fetch(:mode)}",
    "--batch=#{options.fetch(:batch)}"
  ]
end
Open3.popen3(worker_environment, *worker_command, unsetenv_others: true) do |stdin, stdout, stderr, wait_thread|
  protocol_buffer = String.new(encoding: Encoding::BINARY)
  read_protocol_line = lambda do |timeout, label|
    deadline = clock_gettime.call(monotonic_clock) + timeout
    loop do
      if (newline = protocol_buffer.index("\n"))
        return protocol_buffer.slice!(0, newline + 1)
      end
      remaining = deadline - clock_gettime.call(monotonic_clock)
      raise BenchmarkWorkerError, "#{label} timed out" unless remaining.positive? && IO.select([stdout], nil, nil, remaining)
      begin
        protocol_buffer << stdout.read_nonblock(16 * 1024)
      rescue IO::WaitReadable
        next
      rescue EOFError
        return nil
      end
      raise BenchmarkWorkerError, "benchmark worker protocol line is too large" if
        protocol_buffer.bytesize > MAX_PROTOCOL_LINE_BYTES
    end
  end
  terminate_worker = lambda do
    next if wait_thread.join(0.1)

    Process.kill("TERM", wait_thread.pid)
    unless wait_thread.join(1)
      Process.kill("KILL", wait_thread.pid)
      wait_thread.join
    end
  rescue Errno::ESRCH
    wait_thread.join
  end

  begin
    session_nonce = SecureRandom.hex(32)
    stdin.puts(JSON.generate("session_nonce" => session_nonce))
    stdin.flush
    ready_line = read_protocol_line.call(WORKER_START_TIMEOUT_SECONDS, "benchmark worker startup")
    raise BenchmarkWorkerError, "benchmark worker did not start: #{stderr.read}" unless ready_line
    ready = JSON.parse(ready_line)
    expected_ready = {
      "status" => "ready", "fixture_sha256" => sha256.call(source), "session_nonce" => session_nonce
    }
    raise BenchmarkWorkerError, "benchmark worker protocol mismatch" unless ready == expected_ready

    (options.fetch(:warmup) + options.fetch(:iterations)).times do |index|
      measurement_nonce = SecureRandom.hex(32)
      started = clock_gettime.call(monotonic_clock)
      retain = index == options.fetch(:warmup) ? "retain" : "skip"
      stdin.puts("measure #{measurement_nonce} #{retain}")
      stdin.flush
      completion_line = read_protocol_line.call(MEASUREMENT_TIMEOUT_SECONDS, "benchmark worker measurement")
      elapsed = clock_gettime.call(monotonic_clock) - started
      raise BenchmarkWorkerError, "benchmark worker protocol mismatch" unless
        completion_line == "done #{measurement_nonce}\n"
      response_line = read_protocol_line.call(MEASUREMENT_TIMEOUT_SECONDS, "benchmark worker result")
      raise BenchmarkWorkerError, "benchmark worker stopped early: #{stderr.read}" unless response_line
      response = JSON.parse(response_line)
      raise BenchmarkWorkerError, "benchmark worker nonce mismatch" unless
        response.delete("nonce") == measurement_nonce
      next if index < options.fetch(:warmup)

      allocation = response.fetch("allocated_objects")
      retained = response.fetch("retained_result_bytes")
      serialized_hex = response.fetch("serialized_result")
      raise BenchmarkWorkerError, "benchmark worker returned invalid serialized result" unless
        serialized_hex.is_a?(String) && serialized_hex.match?(/\A(?:[0-9a-f]{2})+\z/)
      serialized = [serialized_hex].pack("H*")
      checksum = sha256.call(serialized)
      raise BenchmarkWorkerError, "benchmark worker returned invalid allocations" unless
        allocation.is_a?(Integer) && allocation >= 0
      raise BenchmarkWorkerError, "benchmark worker returned invalid retained size" unless
        retained.nil? || (retained.is_a?(Integer) && retained >= 0)
      samples << elapsed
      allocations << allocation
      checksums << checksum
      retained_result_bytes = retained if retained
    end
    stdin.close
    worker_status = wait_thread.value
    raise BenchmarkWorkerError, "benchmark worker failed: #{stderr.read}" unless worker_status.success?
  ensure
    stdin.close unless stdin.closed?
    terminate_worker.call
  end
end
abort "parser result changed between benchmark iterations" unless checksums.uniq.length == 1
abort "benchmark worker did not report retained result size" unless retained_result_bytes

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
  sandbox: sandbox_metadata,
  environment: ENV.keys.select do |name|
    name == "RUBYOPT" || name == "MALLOC_CONF" ||
      name.start_with?("RUBY_GC_", "RUBY_YJIT_", "JSON5_BENCHMARK_")
  end.sort.to_h { |name| [name.downcase, ENV.fetch(name)] }.merge(
    "rubyopt" => ENV.fetch("RUBYOPT", ""),
    "malloc_conf" => ENV.fetch("MALLOC_CONF", ""),
    "ruby_gc_heap_growth_factor" => worker_environment.fetch("RUBY_GC_HEAP_GROWTH_FACTOR"),
    "ruby_gc_heap_growth_max_slots" => worker_environment.fetch("RUBY_GC_HEAP_GROWTH_MAX_SLOTS"),
    "json5_benchmark_profile" => ENV.fetch("JSON5_BENCHMARK_PROFILE", "default"),
    "lang" => ENV.fetch("LANG", ""),
    "lc_all" => ENV.fetch("LC_ALL", ""),
    "tz" => ENV.fetch("TZ", "")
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
rescue GitTreeVerifier::VerificationError => error
  abort "measured checkout is not an exact Git tree: #{error.message}"
rescue BenchmarkWorkerError, JSON::ParserError, Errno::EPIPE => error
  abort error.message
end
