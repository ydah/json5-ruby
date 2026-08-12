#!/usr/bin/env ruby
# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "optparse"
require "rbconfig"
require "tmpdir"
require "yaml"
require_relative "../script/git_tree_verifier"

class GateError < StandardError; end

root = File.expand_path("..", __dir__)
options = {
  manifest: File.join(root, "benchmark/fixtures.yml"),
  fixtures: File.join(root, "benchmark/fixtures"),
  output: File.expand_path("benchmark-gate", Dir.tmpdir)
}
OptionParser.new do |parser|
  parser.on("--base=PATH") { |value| options[:base] = File.expand_path(value) }
  parser.on("--candidate=PATH") { |value| options[:candidate] = File.expand_path(value) }
  parser.on("--base-revision=SHA") { |value| options[:base_revision] = value }
  parser.on("--candidate-revision=SHA") { |value| options[:candidate_revision] = value }
  parser.on("--manifest=PATH") { |value| options[:manifest] = File.expand_path(value) }
  parser.on("--fixtures=PATH") { |value| options[:fixtures] = File.expand_path(value) }
  parser.on("--output=PATH") { |value| options[:output] = File.expand_path(value) }
  parser.parse!
end

required_options = %i[base candidate base_revision candidate_revision]
missing_options = required_options.reject { |name| options[name] }
abort "missing options: #{missing_options.join(', ')}" unless missing_options.empty?

output_root = options.fetch(:output)
FileUtils.mkdir_p(output_root)
abort "benchmark output directory must be empty" unless Dir.empty?(output_root)
evidence_path = File.join(output_root, "evidence.json")
write_json = lambda do |path, value|
  temporary = "#{path}.tmp-#{Process.pid}"
  File.open(temporary, "wb") do |file|
    file.write(JSON.pretty_generate(value))
    file.write("\n")
    file.flush
    file.fsync
  end
  File.rename(temporary, path)
ensure
  FileUtils.rm_f(temporary) if temporary
end
evidence = {
  "schema_version" => 1,
  "status" => "fail",
  "source_revisions" => {
    "before" => options.fetch(:base_revision),
    "after" => options.fetch(:candidate_revision)
  },
  "harness_revision" => nil,
  "fixture_manifest_sha256" => nil,
  "thresholds_percent" => { "runtime" => 5.0, "allocations" => 5.0 },
  "comparisons" => [],
  "linearity" => [],
  "violations" => []
}

resolve_revision = lambda do |path|
  revision, stderr, status = Open3.capture3("git", "-C", path, "rev-parse", "HEAD")
  raise GateError, "cannot resolve revision for #{path}: #{stderr}" unless status.success?

  revision.strip
end

run_command = lambda do |command, label|
  stdout, stderr, status = Open3.capture3(*command)
  unless status.success?
    message = ["#{label} failed with exit #{status.exitstatus}", stdout, stderr].reject(&:empty?).join("\n")
    raise GateError, message
  end
  stdout
end

begin
  GitTreeVerifier.verify!(root, reject_extra_files: true)
  sha_pattern = /\A[0-9a-f]{40}\z/
  %i[base_revision candidate_revision].each do |name|
    raise GateError, "#{name} must be a full Git SHA" unless options.fetch(name).match?(sha_pattern)
  end
  %i[base candidate].each do |name|
    path = options.fetch(name)
    raise GateError, "#{name} checkout is missing lib/json5.rb" unless File.file?(File.join(path, "lib/json5.rb"))
    actual = resolve_revision.call(path)
    raise GateError, "#{name} checkout revision mismatch" unless actual == options.fetch(:"#{name}_revision")
    GitTreeVerifier.verify!(path, revision: options.fetch(:"#{name}_revision"), reject_extra_files: true)
  end

  evidence["harness_revision"] = resolve_revision.call(root)
  manifest_source = File.binread(options.fetch(:manifest))
  evidence["fixture_manifest_sha256"] = Digest::SHA256.hexdigest(manifest_source)
  manifest = YAML.safe_load(manifest_source, permitted_classes: [], permitted_symbols: [], aliases: false)
  raise GateError, "unsupported benchmark fixture manifest" unless manifest.fetch("fixture_version") == 1
  default_rounds = manifest.fetch("measurement_rounds")
  raise GateError, "benchmark measurement rounds must be a positive even integer" unless
    default_rounds.is_a?(Integer) && default_rounds.positive? && default_rounds.even?

  fixture_digests = {}
  verify_inputs = lambda do
    GitTreeVerifier.verify!(root, revision: evidence.fetch("harness_revision"), reject_extra_files: true)
    %i[base candidate].each do |name|
      GitTreeVerifier.verify!(
        options.fetch(name), revision: options.fetch(:"#{name}_revision"), reject_extra_files: true
      )
    end
    raise GateError, "benchmark fixture manifest changed during measurement" unless
      Digest::SHA256.file(options.fetch(:manifest)).hexdigest == evidence.fetch("fixture_manifest_sha256")
    fixture_digests.each do |path, digest|
      raise GateError, "benchmark fixture changed during measurement: #{File.basename(path)}" unless
        File.file?(path) && Digest::SHA256.file(path).hexdigest == digest
    end
  end

  runner = File.join(root, "benchmark/run.rb")
  comparator = File.join(root, "benchmark/compare.rb")
  measure = lambda do |checkout, revision, fixture, mode, iterations, warmup, batch, output_name|
    fixture_digests[fixture] ||= Digest::SHA256.file(fixture).hexdigest
    output_path = File.join(output_root, output_name)
    command = [
      RbConfig.ruby, runner,
      "--library-path=#{File.join(checkout, 'lib')}",
      "--fixture=#{fixture}",
      "--source-revision=#{revision}",
      "--mode=#{mode}",
      "--batch=#{batch}",
      "--iterations=#{iterations}",
      "--warmup=#{warmup}",
      "--output=#{output_path}"
    ]
    run_command.call(command, "benchmark #{output_name}")
    JSON.parse(File.read(output_path))
  end
  combine_results = lambda do |results|
    combined = results.first.dup
    invariant_fields = %w[
      ruby engine source_revision platform host_os host_cpu cpu_model hostname compiler yjit sandbox environment
      fixture mode fixture_sha256 bytes batch processed_bytes_per_sample warmup checksum
    ]
    results.each do |result|
      invariant_fields.each do |field|
        raise GateError, "confirmation benchmark metadata changed for #{field}" unless
          result.fetch(field) == combined.fetch(field)
      end
    end
    samples = results.flat_map { |result| result.fetch("samples_seconds") }
    allocations = results.flat_map { |result| result.fetch("allocated_objects") }
    median_seconds = samples.sort.fetch(samples.length / 2)
    median_allocations = allocations.sort.fetch(allocations.length / 2)
    processed_bytes = combined.fetch("processed_bytes_per_sample")
    combined.merge!(
      "iterations" => samples.length,
      "samples_seconds" => samples,
      "median_seconds" => median_seconds,
      "p95_seconds" => samples.sort.fetch([(samples.length * 0.95).ceil - 1, 0].max),
      "allocated_objects" => allocations,
      "median_allocated_objects" => median_allocations,
      "allocated_objects_per_kib" => median_allocations / (processed_bytes / 1024.0),
      "retained_result_bytes" => results.map { |result| result.fetch("retained_result_bytes") }.max,
      "megabytes_per_second" => (processed_bytes / 1_000_000.0) / median_seconds,
      "nanoseconds_per_byte" => median_seconds * 1_000_000_000.0 / processed_bytes,
      "documents_per_second" => combined.fetch("batch") / median_seconds
    )
    combined
  end
  compare_results = lambda do |before_path, after_path, gated|
    command = [RbConfig.ruby, comparator]
    command.concat(["--max-regression=5", "--max-allocation-regression=5"]) if gated
    command.concat([before_path, after_path])
    stdout, stderr, status = Open3.capture3(*command)
    [JSON.parse(stdout), stderr, status]
  end

  ids = {}
  manifest.fetch("cases").each do |fixture_case|
    id = fixture_case.fetch("id")
    raise GateError, "invalid or duplicate benchmark case ID #{id.inspect}" unless
      id.is_a?(String) && id.match?(/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/) && !ids[id]
    ids[id] = true
    fixture = File.expand_path(fixture_case.fetch("file"), options.fetch(:fixtures))
    unless fixture.start_with?("#{options.fetch(:fixtures)}#{File::SEPARATOR}") && File.file?(fixture)
      raise GateError, "benchmark fixture is missing or escapes its root: #{fixture_case.fetch('file')}"
    end
    iterations = fixture_case.fetch("iterations")
    warmup = fixture_case.fetch("warmup")
    batch = fixture_case.fetch("batch", 1)
    rounds = fixture_case.fetch("rounds", default_rounds)
    raise GateError, "benchmark iterations must be at least five" unless iterations.is_a?(Integer) && iterations >= 5
    raise GateError, "benchmark warmup must be non-negative" unless warmup.is_a?(Integer) && warmup >= 0
    raise GateError, "benchmark batch must be positive" unless batch.is_a?(Integer) && batch.positive?
    raise GateError, "benchmark case rounds must be a positive even integer" unless
      rounds.is_a?(Integer) && rounds.positive? && rounds.even?

    fixture_case.fetch("modes").each do |mode|
      raise GateError, "invalid benchmark mode #{mode.inspect}" unless %w[value lexer document error stdlib_json].include?(mode)
      key = "#{id}-#{mode}"
      gated = mode != "stdlib_json"
      before_results = []
      after_results = []
      round_results = rounds.times.map do |round_index|
        before_name = "#{key}-before-round-#{round_index + 1}.json"
        after_name = "#{key}-after-round-#{round_index + 1}.json"
        order = round_index.even? ? %w[before after] : %w[after before]
        order.each do |side|
          if side == "before"
            before_results << measure.call(
              options.fetch(:base), options.fetch(:base_revision), fixture, mode,
              iterations, warmup, batch, before_name
            )
          else
            after_results << measure.call(
              options.fetch(:candidate), options.fetch(:candidate_revision), fixture, mode,
              iterations, warmup, batch, after_name
            )
          end
        end
        round_comparison, _round_stderr, _round_status = compare_results.call(
          File.join(output_root, before_name), File.join(output_root, after_name), gated
        )
        if round_comparison.fetch("status") == "invalid"
          raise GateError, "#{key} round #{round_index + 1} comparison is invalid: " \
            "#{round_comparison.fetch('errors').join('; ')}"
        end
        {
          "round" => round_index + 1,
          "order" => order,
          "status" => round_comparison.fetch("status"),
          "metrics" => round_comparison.fetch("metrics"),
          "violations" => round_comparison.fetch("violations", [])
        }
      end
      combined_before_path = File.join(output_root, "#{key}-before-confirmed.json")
      combined_after_path = File.join(output_root, "#{key}-after-confirmed.json")
      write_json.call(combined_before_path, combine_results.call(before_results))
      write_json.call(combined_after_path, combine_results.call(after_results))
      comparison, stderr, status = compare_results.call(combined_before_path, combined_after_path, gated)
      write_json.call(File.join(output_root, "#{key}-comparison.json"), comparison)
      if comparison.fetch("status") == "invalid"
        raise GateError, "#{key} comparison is invalid: #{comparison.fetch('errors').join('; ')}"
      end
      evidence["comparisons"] << {
        "id" => id,
        "mode" => mode,
        "gated" => gated,
        "rounds" => rounds,
        "status" => comparison.fetch("status"),
        "metadata" => comparison.fetch("metadata"),
        "metrics" => comparison.fetch("metrics"),
        "violations" => comparison.fetch("violations", []),
        "round_results" => round_results
      }
      failed_rounds = round_results.select { |result| result.fetch("status") == "fail" }
      failed_rounds.each do |result|
        evidence["violations"] << "#{key} round #{result.fetch('round')}: " \
          "#{result.fetch('violations').join('; ')}"
      end
      unless status.success?
        details = comparison.fetch("violations", comparison.fetch("errors", [stderr])).join("; ")
        evidence["violations"] << "#{key}: #{details}"
      end
    end
  end

  linearity = manifest.fetch("linearity")
  maximum_growth = Float(linearity.fetch("max_growth_4x"))
  raise GateError, "linearity threshold must be finite and greater than four" unless
    maximum_growth.finite? && maximum_growth > 4.0
  linearity.fetch("cases").each do |linearity_case|
    id = linearity_case.fetch("id")
    mode = linearity_case.fetch("mode")
    files = linearity_case.fetch("files")
    raise GateError, "linearity case #{id} must contain 1x, 2x, and 4x inputs" unless files.length == 3
    results = files.each_with_index.map do |name, index|
      fixture = File.expand_path(name, options.fetch(:fixtures))
      unless fixture.start_with?("#{options.fetch(:fixtures)}#{File::SEPARATOR}") && File.file?(fixture)
        raise GateError, "linearity fixture is missing or escapes its root: #{name}"
      end
      measure.call(
        options.fetch(:candidate), options.fetch(:candidate_revision), fixture, mode,
        linearity.fetch("iterations"), linearity.fetch("warmup"), 1,
        "linearity-#{id}-#{index}-after.json"
      )
    end
    sizes = results.map { |result| result.fetch("bytes") }
    raise GateError, "linearity case #{id} fixture sizes are not increasing" unless sizes.each_cons(2).all? { |a, b| b > a }
    growth = results.last.fetch("median_seconds") / results.first.fetch("median_seconds")
    passed = growth <= maximum_growth
    evidence["linearity"] << {
      "id" => id,
      "mode" => mode,
      "bytes" => sizes,
      "median_seconds" => results.map { |result| result.fetch("median_seconds") },
      "growth_4x" => growth,
      "max_growth_4x" => maximum_growth,
      "status" => passed ? "pass" : "fail"
    }
    evidence["violations"] << "linearity-#{id}: growth #{growth} exceeds #{maximum_growth}" unless passed
  end

  verify_inputs.call
  evidence["status"] = "pass" if evidence.fetch("violations").empty?
rescue GateError, GitTreeVerifier::VerificationError, KeyError, TypeError, ArgumentError, SystemCallError,
       JSON::ParserError, Psych::Exception => error
  evidence["violations"] << error.message
ensure
  write_json.call(evidence_path, evidence)
  result_files = Dir[File.join(output_root, "*.json")].reject do |path|
    File.basename(path) == "evidence-manifest.json"
  end
  file_digests = result_files.sort.to_h do |path|
    [File.basename(path), Digest::SHA256.file(path).hexdigest]
  end
  manifest = {
    "schema_version" => 1,
    "harness_revision" => evidence.fetch("harness_revision"),
    "source_revisions" => evidence.fetch("source_revisions"),
    "files" => file_digests
  }
  write_json.call(File.join(output_root, "evidence-manifest.json"), manifest)
end

puts JSON.pretty_generate(evidence)
exit 1 unless evidence.fetch("status") == "pass"
