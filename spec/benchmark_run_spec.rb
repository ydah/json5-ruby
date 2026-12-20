# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark runner trust boundary" do
  it "rejects a mutable revision before loading the measured library" do
    Dir.mktmpdir("json5-benchmark-run-spec") do |directory|
      library = File.join(directory, "lib")
      marker = File.join(directory, "loaded")
      FileUtils.mkdir_p(library)
      File.write(File.join(library, "json5.rb"), "File.write(#{marker.dump}, 'loaded')\n")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--source-revision=main"
      )

      expect(status).not_to be_success
      expect(stderr).to include("source revision must be a full Git SHA")
      expect(File.exist?(marker)).to be(false)
    end
  end

  it "binds timing and allocation primitives before loading candidate code" do
    Dir.mktmpdir("json5-benchmark-run-adversarial") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        module JSON5
          class Limits
            def self.unbounded = new
          end
          def self.parse(*)
            2_000.times { Object.new }
            sleep 0.002
            nil
          end
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")
      output = File.join(directory, "result.json")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=3",
        "--warmup=0",
        "--output=#{output}"
      )

      expect(status).to be_success, stderr
      result = JSON.parse(File.read(output))
      expect(result.fetch("median_seconds")).to be >= 0.002
      expect(result.fetch("median_allocated_objects")).to be >= 2_000
    end
  end

  it "rejects ignored checkout content before candidate code is loaded" do
    Dir.mktmpdir("json5-benchmark-run-ignored") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      marker = File.join(directory, "loaded")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(directory, ".gitignore"), "ignored.rb\n")
      File.write(File.join(directory, "ignored.rb"), "File.write(#{marker.dump}, 'loaded')\n")
      File.write(File.join(library, "json5.rb"), "require_relative '../ignored'\n")
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", ".gitignore", "lib/json5.rb", "fixture.json5") or
        raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to include("untracked, ignored, or symlinked files")
      expect(File.exist?(marker)).to be(false)
    end
  end

  it "rejects attempts to replace captured Method dispatch" do
    Dir.mktmpdir("json5-benchmark-run-method") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        class Method
          def call(*) = 0
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to include("benchmark worker did not start")
    end
  end

  it "rejects attempts to replace the worker Proc dispatch" do
    Dir.mktmpdir("json5-benchmark-run-proc") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        class Proc
          def call(*)
            STDOUT.write("done\\n")
            STDOUT.write('{"allocated_objects":0,"retained_result_bytes":0,"serialized_result":"BAgw"}' + "\\n")
            exit!
          end
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to include("benchmark worker did not start")
    end
  end

  it "does not expose the parent environment to candidate code" do
    Dir.mktmpdir("json5-benchmark-run-environment") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        expected = %w[
          JSON5_BENCHMARK_PROFILE LANG LC_ALL MALLOC_CONF RUBYOPT TZ
          RUBY_GC_HEAP_GROWTH_FACTOR RUBY_GC_HEAP_GROWTH_MAX_SLOTS
        ]
        unexpected = ENV.keys - expected - ["__CF_USER_TEXT_ENCODING"]
        raise "worker environment mismatch: \#{ENV.to_h.inspect}" unless unexpected.empty?
        raise "parent environment leaked" if ENV.key?("JSON5_PARENT_SECRET")
        module JSON5
          class Limits
            def self.unbounded = new
          end
          def self.parse(*) = nil
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        { "JSON5_PARENT_SECRET" => "must-not-leak" },
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).to be_success, stderr
    end
  end

  it "reads and authenticates the fixture before loading candidate code" do
    Dir.mktmpdir("json5-benchmark-run-fixture") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        File.write(#{fixture.dump}, "false")
        module JSON5
          class Limits
            def self.unbounded = new
          end
          def self.parse(source, **) = source
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")
      output = File.join(File.dirname(directory), "#{File.basename(directory)}-result.json")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0",
        "--output=#{output}"
      )

      expect(status).to be_success, stderr
      result = JSON.parse(File.read(output))
      expect(result.fetch("fixture_sha256")).to eq(Digest::SHA256.hexdigest("null"))
      expect(result.fetch("checksum")).to eq(Digest::SHA256.hexdigest(Marshal.dump("null")))
      expect(File.binread(fixture)).to eq("false")
    ensure
      FileUtils.rm_f(output) if output
    end
  end

  it "rejects the stable profile on an unsupported OS before loading candidate code" do
    Dir.mktmpdir("json5-benchmark-run-sandbox") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      marker = File.join(directory, "loaded")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), "File.write(#{marker.dump}, 'loaded')\n")
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        { "JSON5_BENCHMARK_PROFILE" => "stable-ephemeral-self-hosted" },
        RbConfig.ruby,
        "-rrbconfig",
        "-e", 'RbConfig::CONFIG["host_os"] = "unsupported"; load ARGV.shift',
        "--", File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to include("stable benchmark sandbox requires Linux")
      expect(File.exist?(marker)).to be(false)
    end
  end

  it "does not accept candidate writes to the worker protocol stream" do
    Dir.mktmpdir("json5-benchmark-run-protocol") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        payload = '{"status":"ready","fixture_sha256":"74234e98afe7498fb5daf1f36ac2d78acc339464f950703b8c019892f982b90b"}' + "\n"
        3.upto(32) do |descriptor|
          begin
            io = IO.for_fd(descriptor, "w", autoclose: false)
            io.write(payload)
            io.flush
            exit!
          rescue SystemCallError, IOError
          end
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to match(/benchmark worker (?:did not start|protocol mismatch)/)
    end
  end

  it "rejects candidate background threads before measurement starts" do
    Dir.mktmpdir("json5-benchmark-run-thread") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        Thread.new { loop { sleep 1 } }
        module JSON5
          class Limits
            def self.unbounded = new
          end
          def self.parse(*) = nil
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to include("benchmark worker did not start")
    end
  end

  it "kills a candidate that hangs during measurement" do
    Dir.mktmpdir("json5-benchmark-run-timeout") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      marker = File.join(directory, "worker.pid")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        module JSON5
          class Limits
            def self.unbounded = new
          end
          def self.parse(*)
            File.write(#{marker.dump}, Process.pid.to_s)
            trap("TERM") {}
            loop { sleep 1 }
          end
        end
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      _stdout, stderr, status = Open3.capture3(
        { "JSON5_BENCHMARK_MEASUREMENT_TIMEOUT_SECONDS" => "1" },
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(status).not_to be_success
      expect(stderr).to include("benchmark worker measurement timed out")
      expect(elapsed).to be < 4
      pid = Integer(File.read(marker), 10)
      expect { Process.kill(0, pid) }.to raise_error(Errno::ESRCH)
    end
  end

  it "kills a candidate that hangs while loading" do
    Dir.mktmpdir("json5-benchmark-run-startup-timeout") do |directory|
      library = File.join(directory, "lib")
      fixture = File.join(directory, "fixture.json5")
      marker = File.join(directory, "worker.pid")
      FileUtils.mkdir_p(library)
      File.write(fixture, "null")
      File.write(File.join(library, "json5.rb"), <<~RUBY)
        File.write(#{marker.dump}, Process.pid.to_s)
        trap("TERM") {}
        loop { sleep 1 }
      RUBY
      system("git", "init", "-q", directory) or raise "git init failed"
      system("git", "-C", directory, "add", "lib/json5.rb", "fixture.json5") or raise "git add failed"
      identity = {
        "GIT_AUTHOR_NAME" => "Benchmark Test",
        "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
        "GIT_COMMITTER_NAME" => "Benchmark Test",
        "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
      }
      system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
      revision, = Open3.capture2("git", "-C", directory, "rev-parse", "HEAD")
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      _stdout, stderr, status = Open3.capture3(
        { "JSON5_BENCHMARK_START_TIMEOUT_SECONDS" => "1" },
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(status).not_to be_success
      expect(stderr).to include("benchmark worker startup timed out")
      expect(elapsed).to be < 4
      pid = Integer(File.read(marker), 10)
      expect { Process.kill(0, pid) }.to raise_error(Errno::ESRCH)
    end
  end
end
