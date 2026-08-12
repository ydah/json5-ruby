# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark result comparison" do
  def result(seconds: 1.0, allocations: 100, hostname: "runner-1", checksum: "a" * 64)
    {
      "ruby" => RUBY_DESCRIPTION,
      "engine" => RbConfig::CONFIG.fetch("ruby_version"),
      "platform" => RUBY_PLATFORM,
      "host_os" => RbConfig::CONFIG.fetch("host_os"),
      "host_cpu" => RbConfig::CONFIG.fetch("host_cpu"),
      "cpu_model" => "test cpu",
      "hostname" => hostname,
      "compiler" => "test compiler",
      "yjit" => false,
      "environment" => { "rubyopt" => "", "malloc_conf" => "", "benchmark_profile" => "test" },
      "fixture" => "sample.json5",
      "fixture_sha256" => "b" * 64,
      "bytes" => 72,
      "iterations" => 3,
      "warmup" => 1,
      "samples_seconds" => [seconds, seconds, seconds],
      "median_seconds" => seconds,
      "p95_seconds" => seconds,
      "allocated_objects" => [allocations, allocations, allocations],
      "median_allocated_objects" => allocations,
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
      result(seconds: 1.05, allocations: 105),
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

    expect(environment_status.exitstatus).to eq(2)
    expect(environment_report.fetch("status")).to eq("invalid")
    expect(checksum_status.exitstatus).to eq(2)
    expect(checksum_report.fetch("status")).to eq("invalid")
  end

  it "rejects zero, non-finite, and internally inconsistent metrics" do
    zero_report, _stderr, zero_status = compare(result, result(seconds: 0))
    inconsistent = result.merge("median_seconds" => 2.0)
    inconsistent_report, _stderr, inconsistent_status = compare(result, inconsistent)

    expect(zero_status.exitstatus).to eq(2)
    expect(zero_report.fetch("status")).to eq("invalid")
    expect(inconsistent_status.exitstatus).to eq(2)
    expect(inconsistent_report.fetch("status")).to eq("invalid")
  end
end
