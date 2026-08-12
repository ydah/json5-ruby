# frozen_string_literal: true

require "json"
require "digest"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark result comparison" do
  def result(seconds: 1.0, allocations: 100, hostname: "runner-1", checksum: "a" * 64,
             source_revision: "1" * 40, environment: nil)
    {
      "ruby" => RUBY_DESCRIPTION,
      "engine" => RbConfig::CONFIG.fetch("ruby_version"),
      "source_revision" => source_revision,
      "platform" => RUBY_PLATFORM,
      "host_os" => RbConfig::CONFIG.fetch("host_os"),
      "host_cpu" => RbConfig::CONFIG.fetch("host_cpu"),
      "cpu_model" => "test cpu",
      "hostname" => hostname,
      "compiler" => "test compiler",
      "yjit" => false,
      "sandbox" => { "type" => "none", "version" => "none" },
      "environment" => environment || {
        "rubyopt" => "",
        "malloc_conf" => "",
        "ruby_gc_heap_growth_factor" => "1.1",
        "ruby_gc_heap_growth_max_slots" => "10000",
        "json5_benchmark_profile" => "test"
      },
      "fixture" => "sample.json5",
      "mode" => "value",
      "fixture_sha256" => "b" * 64,
      "bytes" => 72,
      "batch" => 1,
      "processed_bytes_per_sample" => 72,
      "iterations" => 3,
      "warmup" => 1,
      "samples_seconds" => [seconds, seconds, seconds],
      "median_seconds" => seconds,
      "p95_seconds" => seconds,
      "allocated_objects" => [allocations, allocations, allocations],
      "median_allocated_objects" => allocations,
      "allocated_objects_per_kib" => allocations / (72 / 1024.0),
      "retained_result_bytes" => 40,
      "megabytes_per_second" => seconds.zero? ? 0 : 72 / 1_000_000.0 / seconds,
      "nanoseconds_per_byte" => seconds * 1_000_000_000.0 / 72,
      "documents_per_second" => seconds.zero? ? 0 : 1.0 / seconds,
      "checksum" => checksum
    }
  end

  def compare(before, after, *options)
    Dir.mktmpdir("json5-benchmark-spec") do |directory|
      before_path = File.join(directory, "before.json")
      after_path = File.join(directory, "after.json")
      File.write(before_path, JSON.generate(before))
      File.write(after_path, JSON.generate(after))
      stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/compare.rb", __dir__),
        *options,
        before_path,
        after_path
      )
      [JSON.parse(stdout), stderr, status]
    end
  end

  it "accepts runtime and allocation values exactly at their thresholds" do
    report, stderr, status = compare(
      result,
      result(seconds: 1.05, allocations: 105, source_revision: "2" * 40),
      "--max-regression=5",
      "--max-allocation-regression=5"
    )

    expect(status).to be_success
    expect(stderr).to be_empty
    expect(report.fetch("status")).to eq("pass")
  end

  it "fails when either threshold is exceeded" do
    report, _stderr, status = compare(result, result(seconds: 1.051), "--max-regression=5")

    expect(status.exitstatus).to eq(1)
    expect(report.fetch("status")).to eq("fail")
  end

  it "rejects different environments and semantic checksums" do
    environment_report, _stderr, environment_status = compare(result, result(hostname: "runner-2"))
    checksum_report, _stderr, checksum_status = compare(result, result(checksum: "c" * 64))
    gc_environment = result.fetch("environment").merge("ruby_gc_heap_growth_factor" => "1.2")
    gc_report, _stderr, gc_status = compare(result, result(environment: gc_environment))

    expect(environment_status.exitstatus).to eq(2)
    expect(environment_report.fetch("status")).to eq("invalid")
    expect(checksum_status.exitstatus).to eq(2)
    expect(checksum_report.fetch("status")).to eq("invalid")
    expect(gc_status.exitstatus).to eq(2)
    expect(gc_report.fetch("status")).to eq("invalid")
  end

  it "rejects zero, non-finite, and internally inconsistent metrics" do
    zero_report, _stderr, zero_status = compare(result, result(seconds: 0))
    inconsistent = result.merge("median_seconds" => 2.0)
    inconsistent_report, _stderr, inconsistent_status = compare(result, inconsistent)
    forged_derived = result.merge("megabytes_per_second" => 99_999.0)
    forged_report, _stderr, forged_status = compare(result, forged_derived)

    expect(zero_status.exitstatus).to eq(2)
    expect(zero_report.fetch("status")).to eq("invalid")
    expect(inconsistent_status.exitstatus).to eq(2)
    expect(inconsistent_report.fetch("status")).to eq("invalid")
    expect(forged_status.exitstatus).to eq(2)
    expect(forged_report.fetch("status")).to eq("invalid")
  end


  it "keeps committed baseline provenance synchronized" do
    baseline = JSON.parse(File.read(File.expand_path("../benchmark/results/baseline.json", __dir__)))
    revision = File.read(File.expand_path("../benchmark/baseline.commit", __dir__)).strip

    expect(baseline.fetch("source_revision")).to eq(revision)
    expect(system("git", "-C", File.expand_path("..", __dir__), "cat-file", "-e", "#{revision}^{commit}")).to be(true)
    source, status = Open3.capture2(
      "git", "-C", File.expand_path("..", __dir__), "show", "#{revision}:benchmark/fixtures/sample.json5"
    )
    expect(status).to be_success
    expect(Digest::SHA256.hexdigest(source)).to eq(baseline.fetch("fixture_sha256"))
  end
end
