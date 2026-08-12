# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark suite gate" do
  def commit_fixture(directory, implementation)
    FileUtils.mkdir_p(File.join(directory, "lib"))
    File.write(File.join(directory, "lib/json5.rb"), implementation)
    system("git", "init", "-q", directory) or raise "git init failed"
    system("git", "-C", directory, "add", "lib/json5.rb") or raise "git add failed"
    identity = {
      "GIT_AUTHOR_NAME" => "Benchmark Test",
      "GIT_AUTHOR_EMAIL" => "benchmark@example.invalid",
      "GIT_COMMITTER_NAME" => "Benchmark Test",
      "GIT_COMMITTER_EMAIL" => "benchmark@example.invalid"
    }
    system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
    Open3.capture2("git", "-C", directory, "rev-parse", "HEAD").first.strip
  end

  it "confirms an initial threshold failure across three measurement rounds" do
    Dir.mktmpdir("json5-benchmark-gate-spec") do |directory|
      base = File.join(directory, "base")
      candidate = File.join(directory, "candidate")
      fixtures = File.join(directory, "fixtures")
      output = File.join(directory, "output")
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

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby, File.expand_path("../benchmark/gate.rb", __dir__),
        "--base=#{base}", "--candidate=#{candidate}",
        "--base-revision=#{base_revision}", "--candidate-revision=#{candidate_revision}",
        "--manifest=#{manifest}", "--fixtures=#{fixtures}", "--output=#{output}"
      )

      expect(status.exitstatus).to eq(1), stderr
      evidence = JSON.parse(File.read(File.join(output, "evidence.json")))
      expect(evidence.fetch("comparisons")).not_to be_empty, JSON.pretty_generate(evidence)
      comparison = evidence.fetch("comparisons").fetch(0)
      expect(evidence.fetch("status")).to eq("fail")
      expect(comparison.fetch("rounds")).to eq(3)
      expect(comparison.fetch("status")).to eq("fail")
      expect(comparison.fetch("violations")).not_to be_empty
    end
  end
end
