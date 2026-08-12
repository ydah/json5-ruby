#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "optparse"

class ComparisonError < StandardError; end

COMPARABLE_METADATA = %w[
  fixture mode fixture_sha256 bytes ruby engine platform host_os host_cpu cpu_model hostname
  compiler yjit sandbox environment iterations warmup batch processed_bytes_per_sample checksum
].freeze
PERCENT_EPSILON = 1e-9

def finite_number!(value, field, minimum: nil, strictly_positive: false)
  unless value.is_a?(Numeric) && value.finite?
    raise ComparisonError, "#{field} must be a finite number"
  end
  if strictly_positive && !value.positive?
    raise ComparisonError, "#{field} must be greater than zero"
  end
  if minimum && value < minimum
    raise ComparisonError, "#{field} must be at least #{minimum}"
  end

  value
end

def load_result(path, label)
  result = JSON.parse(File.read(path))
  raise ComparisonError, "#{label} result must be a JSON object" unless result.is_a?(Hash)

  %w[ruby engine source_revision platform host_os host_cpu cpu_model hostname compiler fixture mode fixture_sha256].each do |field|
    value = result[field]
    raise ComparisonError, "#{label}.#{field} must be a non-empty string" unless value.is_a?(String) && !value.empty?
  end
  unless result.fetch("fixture_sha256").match?(/\A[0-9a-f]{64}\z/)
    raise ComparisonError, "#{label}.fixture_sha256 must be a lowercase SHA-256 digest"
  end
  unless result.fetch("source_revision").match?(/\A[0-9a-f]{40}\z/)
    raise ComparisonError, "#{label}.source_revision must be a full Git SHA"
  end
  unless result["bytes"].is_a?(Integer) && result.fetch("bytes").positive?
    raise ComparisonError, "#{label}.bytes must be a positive integer"
  end
  unless result["iterations"].is_a?(Integer) && result.fetch("iterations").positive?
    raise ComparisonError, "#{label}.iterations must be a positive integer"
  end
  unless result["warmup"].is_a?(Integer) && result.fetch("warmup") >= 0
    raise ComparisonError, "#{label}.warmup must be a non-negative integer"
  end
  unless result["batch"].is_a?(Integer) && result.fetch("batch").positive?
    raise ComparisonError, "#{label}.batch must be a positive integer"
  end
  unless result["processed_bytes_per_sample"] == result.fetch("bytes") * result.fetch("batch")
    raise ComparisonError, "#{label}.processed_bytes_per_sample does not match bytes and batch"
  end
  unless result["yjit"] == true || result["yjit"] == false
    raise ComparisonError, "#{label}.yjit must be true or false"
  end
  sandbox = result["sandbox"]
  unless sandbox.is_a?(Hash) && sandbox.keys.sort == %w[type version] &&
      sandbox.values.all? { |value| value.is_a?(String) && !value.empty? }
    raise ComparisonError, "#{label}.sandbox must contain non-empty type and version strings"
  end
  environment = result["environment"]
  required_environment = %w[json5_benchmark_profile malloc_conf rubyopt]
  unless environment.is_a?(Hash) && (required_environment - environment.keys).empty? &&
      environment.keys.all? { |name| name.match?(/\A[a-z0-9_]+\z/) } &&
      environment.values.all? { |value| value.is_a?(String) }
    raise ComparisonError, "#{label}.environment values must be strings"
  end
  unless result["checksum"].is_a?(String) && result.fetch("checksum").match?(/\A[0-9a-f]{64}\z/)
    raise ComparisonError, "#{label}.checksum must be a lowercase SHA-256 digest"
  end

  finite_number!(result["median_seconds"], "#{label}.median_seconds", strictly_positive: true)
  finite_number!(result["p95_seconds"], "#{label}.p95_seconds", strictly_positive: true)
  finite_number!(result["median_allocated_objects"], "#{label}.median_allocated_objects", minimum: 0)
  finite_number!(result["allocated_objects_per_kib"], "#{label}.allocated_objects_per_kib", minimum: 0)
  finite_number!(result["retained_result_bytes"], "#{label}.retained_result_bytes", minimum: 0)
  finite_number!(result["megabytes_per_second"], "#{label}.megabytes_per_second", strictly_positive: true)
  finite_number!(result["nanoseconds_per_byte"], "#{label}.nanoseconds_per_byte", strictly_positive: true)
  finite_number!(result["documents_per_second"], "#{label}.documents_per_second", strictly_positive: true)

  samples = result["samples_seconds"]
  unless samples.is_a?(Array) && samples.length == result.fetch("iterations")
    raise ComparisonError, "#{label}.samples_seconds length must equal iterations"
  end
  samples.each_with_index do |sample, index|
    finite_number!(sample, "#{label}.samples_seconds[#{index}]", strictly_positive: true)
  end

  allocations = result["allocated_objects"]
  unless allocations.is_a?(Array) && allocations.length == result.fetch("iterations")
    raise ComparisonError, "#{label}.allocated_objects length must equal iterations"
  end
  allocations.each_with_index do |allocation, index|
    unless allocation.is_a?(Integer) && allocation >= 0
      raise ComparisonError, "#{label}.allocated_objects[#{index}] must be a non-negative integer"
    end
  end

  expected_median = samples.sort.fetch(samples.length / 2)
  expected_p95 = samples.sort.fetch([(samples.length * 0.95).ceil - 1, 0].max)
  expected_allocation_median = allocations.sort.fetch(allocations.length / 2)
  unless result.fetch("median_seconds") == expected_median
    raise ComparisonError, "#{label}.median_seconds does not match samples_seconds"
  end
  unless result.fetch("p95_seconds") == expected_p95
    raise ComparisonError, "#{label}.p95_seconds does not match samples_seconds"
  end
  unless result.fetch("median_allocated_objects") == expected_allocation_median
    raise ComparisonError, "#{label}.median_allocated_objects does not match allocated_objects"
  end
  processed_bytes = result.fetch("processed_bytes_per_sample")
  expected_derived = {
    "allocated_objects_per_kib" => expected_allocation_median / (processed_bytes / 1024.0),
    "megabytes_per_second" => (processed_bytes / 1_000_000.0) / expected_median,
    "nanoseconds_per_byte" => expected_median * 1_000_000_000.0 / processed_bytes,
    "documents_per_second" => result.fetch("batch") / expected_median
  }
  expected_derived.each do |field, expected|
    unless result.fetch(field) == expected
      raise ComparisonError, "#{label}.#{field} does not match its source metrics"
    end
  end

  result
rescue SystemCallError => error
  raise ComparisonError, "#{label} result cannot be read: #{error.message}"
rescue JSON::ParserError => error
  raise ComparisonError, "#{label} result is not valid JSON: #{error.message}"
end

def validate_comparability!(before, after)
  mismatches = COMPARABLE_METADATA.filter_map do |field|
    next if before.fetch(field) == after.fetch(field)

    "#{field}: #{before.fetch(field).inspect} != #{after.fetch(field).inspect}"
  end
  return if mismatches.empty?

  raise ComparisonError, "benchmark metadata does not match (#{mismatches.join('; ')})"
end

options = {}
parser = OptionParser.new do |commands|
  commands.banner = "Usage: #{File.basename($PROGRAM_NAME)} [options] BEFORE.json AFTER.json"
  commands.on("--max-regression=PERCENT", Float, "Fail if median runtime regresses by more than PERCENT") do |value|
    options[:max_regression] = value
  end
  commands.on(
    "--max-allocation-regression=PERCENT", Float,
    "Fail if median allocations regress by more than PERCENT"
  ) do |value|
    options[:max_allocation_regression] = value
  end
  commands.on("-h", "--help", "Show this help") do
    puts commands
    exit
  end
end

begin
  parser.parse!
  raise ComparisonError, parser.banner unless ARGV.length == 2

  options.each do |name, value|
    finite_number!(value, name.to_s, minimum: 0)
  end

  before = load_result(ARGV.fetch(0), "before")
  after = load_result(ARGV.fetch(1), "after")
  validate_comparability!(before, after)

  latency_ratio = after.fetch("median_seconds") / before.fetch("median_seconds")
  throughput_ratio = 1.0 / latency_ratio
  runtime_regression = (latency_ratio - 1.0) * 100.0

  before_allocations = before.fetch("median_allocated_objects").to_f
  after_allocations = after.fetch("median_allocated_objects").to_f
  allocation_ratio = if before_allocations.zero?
                       after_allocations.zero? ? 1.0 : nil
                     else
                       after_allocations / before_allocations
                     end
  allocation_regression = allocation_ratio && ((allocation_ratio - 1.0) * 100.0)

  violations = []
  max_regression = options[:max_regression]
  if max_regression && runtime_regression - max_regression > PERCENT_EPSILON
    violations << format("runtime regression %.3f%% exceeds %.3f%%", runtime_regression, max_regression)
  end

  max_allocation_regression = options[:max_allocation_regression]
  if max_allocation_regression
    if allocation_regression.nil?
      violations << "allocation regression cannot be calculated from a zero baseline"
    elsif allocation_regression - max_allocation_regression > PERCENT_EPSILON
      violations << format(
        "allocation regression %.3f%% exceeds %.3f%%",
        allocation_regression,
        max_allocation_regression
      )
    end
  end

  gated = max_regression || max_allocation_regression
  status = if violations.any?
             "fail"
           elsif gated
             "pass"
           else
             "report"
           end
  report = {
    "status" => status,
    "source_revisions" => {
      "before" => before.fetch("source_revision"),
      "after" => after.fetch("source_revision")
    },
    "metadata" => COMPARABLE_METADATA.to_h { |field| [field, before.fetch(field)] },
    "thresholds_percent" => {
      "runtime" => max_regression,
      "allocations" => max_allocation_regression
    },
    "metrics" => {
      "before_median_seconds" => before.fetch("median_seconds"),
      "after_median_seconds" => after.fetch("median_seconds"),
      "before_p95_seconds" => before.fetch("p95_seconds"),
      "after_p95_seconds" => after.fetch("p95_seconds"),
      "latency_ratio" => latency_ratio,
      "throughput_ratio" => throughput_ratio,
      "runtime_regression_percent" => runtime_regression,
      "before_median_allocated_objects" => before.fetch("median_allocated_objects"),
      "after_median_allocated_objects" => after.fetch("median_allocated_objects"),
      "allocation_ratio" => allocation_ratio,
      "allocation_regression_percent" => allocation_regression
    },
    "violations" => violations
  }
  puts JSON.pretty_generate(report)
  exit 1 if violations.any?
rescue ComparisonError, OptionParser::ParseError, KeyError, TypeError => error
  puts JSON.pretty_generate("status" => "invalid", "errors" => [error.message])
  exit 2
end
