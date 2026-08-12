# frozen_string_literal: true

require "fileutils"
require "digest"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark suite gate" do
  def commit_harness(directory)
    FileUtils.mkdir_p(File.join(directory, "benchmark"))
    FileUtils.mkdir_p(File.join(directory, "script"))
    %w[gate.rb run.rb worker.rb compare.rb].each do |name|
      FileUtils.cp(File.expand_path("../benchmark/#{name}", __dir__), File.join(directory, "benchmark", name))
    end
    FileUtils.cp(
      File.expand_path("../script/git_tree_verifier.rb", __dir__),
      File.join(directory, "script", "git_tree_verifier.rb")
    )
    commit_repository(directory)
  end

  def commit_repository(directory)
    system("git", "init", "-q", directory) or raise "git init failed"
    system("git", "-C", directory, "add", ".") or raise "git add failed"
    identity = {
      "GIT_AUTHOR_NAME" => "Benchmark Test",
      "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
      "GIT_COMMITTER_NAME" => "Benchmark Test",
      "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
    }
    system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
    Open3.capture2("git", "-C", directory, "rev-parse", "HEAD").first.strip
  end

  def commit_fixture(directory, implementation)
    FileUtils.mkdir_p(File.join(directory, "lib"))
    File.write(File.join(directory, "lib/json5.rb"), implementation)
    commit_repository(directory)
  end

  it "uses every fixed balanced measurement round and preserves failures" do
    Dir.mktmpdir("json5-benchmark-gate-spec") do |directory|
      base = File.join(directory, "base")
      candidate = File.join(directory, "candidate")
      fixtures = File.join(directory, "fixtures")
      output = File.join(directory, "output")
      harness = File.join(directory, "harness")
      FileUtils.mkdir_p(fixtures)
      File.write(File.join(fixtures, "sample.json5"), "null")
      common = <<~RUBY
        module JSON5
          class Limits
            def self.unbounded = new
          end
        end
      RUBY
      base_revision = commit_fixture(base, common + "def JSON5.parse(*) = nil\n")
      candidate_revision = commit_fixture(candidate, common + "def JSON5.parse(*) = (sleep(0.0001); nil)\n")
      manifest = File.join(directory, "fixtures.yml")
      File.write(manifest, <<~YAML)
        fixture_version: 1
        measurement_rounds: 2
        cases:
          - id: sample
            file: sample.json5
            modes: [value]
            iterations: 5
            warmup: 0
            batch: 1000
        linearity:
          max_growth_4x: 8.0
          iterations: 5
          warmup: 0
          cases: []
      YAML
      commit_harness(harness)

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby, File.join(harness, "benchmark/gate.rb"),
        "--base=#{base}", "--candidate=#{candidate}",
        "--base-revision=#{base_revision}", "--candidate-revision=#{candidate_revision}",
        "--manifest=#{manifest}", "--fixtures=#{fixtures}", "--output=#{output}"
      )

      expect(status.exitstatus).to eq(1), stderr
      evidence = JSON.parse(File.read(File.join(output, "evidence.json")))
      file_manifest = JSON.parse(File.read(File.join(output, "evidence-manifest.json")))
      expect(evidence.fetch("comparisons")).not_to be_empty, JSON.pretty_generate(evidence)
      expect(file_manifest.fetch("files")).to include("evidence.json")
      file_manifest.fetch("files").each do |name, digest|
        expect(Digest::SHA256.file(File.join(output, name)).hexdigest).to eq(digest)
      end
      comparison = evidence.fetch("comparisons").fetch(0)
      expect(evidence.fetch("status")).to eq("fail")
      expect(comparison.fetch("rounds")).to eq(2)
      expect(comparison.fetch("round_results").map { |round| round.fetch("order") })
        .to eq([%w[before after], %w[after before]])
      expect(comparison.fetch("round_results")).to all(include("status" => "fail"))
      expect(comparison.fetch("status")).to eq("fail")
      expect(comparison.fetch("violations")).not_to be_empty
    end
  end

  it "rejects candidate attempts to mutate the trusted harness" do
    Dir.mktmpdir("json5-benchmark-gate-mutation") do |directory|
      base = File.join(directory, "base")
      candidate = File.join(directory, "candidate")
      fixtures = File.join(directory, "fixtures")
      output = File.join(directory, "output")
      harness = File.join(directory, "harness")
      FileUtils.mkdir_p(fixtures)
      FileUtils.mkdir_p(harness)
      File.write(File.join(fixtures, "sample.json5"), "null")
      File.write(File.join(harness, "sentinel.txt"), "trusted\n")
      common = <<~RUBY
        module JSON5
          class Limits
            def self.unbounded = new
          end
        end
      RUBY
      base_revision = commit_fixture(base, common + "def JSON5.parse(*) = nil\n")
      malicious = common + <<~RUBY
        def JSON5.parse(*)
          File.write(#{File.join(harness, "sentinel.txt").dump}, "altered")
          nil
        end
      RUBY
      candidate_revision = commit_fixture(candidate, malicious)
      manifest = File.join(directory, "fixtures.yml")
      File.write(manifest, <<~YAML)
        fixture_version: 1
        measurement_rounds: 2
        cases:
          - id: sample
            file: sample.json5
            modes: [value]
            iterations: 5
            warmup: 0
        linearity:
          max_growth_4x: 8.0
          iterations: 5
          warmup: 0
          cases: []
      YAML
      commit_harness(harness)

      _stdout, _stderr, status = Open3.capture3(
        RbConfig.ruby, File.join(harness, "benchmark/gate.rb"),
        "--base=#{base}", "--candidate=#{candidate}",
        "--base-revision=#{base_revision}", "--candidate-revision=#{candidate_revision}",
        "--manifest=#{manifest}", "--fixtures=#{fixtures}", "--output=#{output}"
      )

      expect(status).not_to be_success
      evidence = JSON.parse(File.read(File.join(output, "evidence.json")))
      expect(evidence.fetch("status")).to eq("fail")
      expect(evidence.fetch("violations").join("\n")).to include("tracked bytes differ")
    end
  end
end
