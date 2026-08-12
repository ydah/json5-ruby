# frozen_string_literal: true

require "fileutils"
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

  it "requires the stable OS sandbox before loading candidate code" do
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
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--fixture=#{fixture}",
        "--source-revision=#{revision.strip}",
        "--iterations=1",
        "--warmup=0"
      )

      expect(status).not_to be_success
      expect(stderr).to include("stable benchmark sandbox requires")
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
        STDOUT.write('{"status":"ready"}' + "\n")
        STDOUT.write("done\n")
        STDOUT.write('{"allocated_objects":0,"retained_result_bytes":0,"serialized_result":"04086f3a00"}' + "\n")
        exit!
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
end
