# frozen_string_literal: true

require "bundler/gem_tasks"
require "json"
require "open3"
require "rspec/core/rake_task"

RSpec::Core::RakeTask.new(:spec)

task :fuzz do
  ruby "script/run_fuzz"
end

RSpec::Core::RakeTask.new(:adversarial) do |task|
  task.pattern = "spec/adversarial_spec.rb"
end

task :generated do
  ruby "script/check_generated"
end

namespace :generated do
  task :update do
    ruby "script/generate_parser"
    ruby "script/generate_unicode_tables"
  end
end

task :conformance do
  ruby "script/run_conformance"
  ruby "script/check_conformance"
end

namespace :conformance do
  task :update do
    ruby "script/update_conformance_report"
  end
end

task :security => :adversarial do
  ruby "script/check_security"
end

task :package do
  ruby "script/check_package"
end

namespace :benchmark do
  desc "Compare same-environment benchmark results with an explicit regression threshold"
  task :check, [:before, :after, :max_regression, :max_allocation_regression] do |_task, arguments|
    before = arguments[:before]
    after = arguments[:after]
    max_regression = arguments[:max_regression]
    abort 'usage: rake "benchmark:check[BEFORE.json,AFTER.json,MAX_PERCENT]"' unless before && after && max_regression

    command = ["benchmark/compare.rb", "--max-regression=#{max_regression}"]
    if arguments[:max_allocation_regression]
      command << "--max-allocation-regression=#{arguments[:max_allocation_regression]}"
    end
    ruby(*command, before, after)
  end
end

namespace :release do
  desc "Require every release input to be committed"
  task :clean do
    root = File.expand_path(__dir__)
    stdout, stderr, status = Open3.capture3("git", "-C", root, "status", "--porcelain=v1", "--untracked-files=all")
    abort "cannot inspect release worktree:\n#{stderr}" unless status.success?
    abort "release worktree is not clean:\n#{stdout}" unless stdout.empty?
  end

  desc "Require passing stable-runner benchmark evidence for the exact release commit"
  task :benchmark do
    root = File.expand_path(__dir__)
    evidence_path = ENV["JSON5_BENCHMARK_EVIDENCE"]
    abort "set JSON5_BENCHMARK_EVIDENCE to the benchmark gate comparison JSON" unless evidence_path
    report = JSON.parse(File.read(evidence_path))
    revision, status = Open3.capture2("git", "-C", root, "rev-parse", "HEAD")
    abort "cannot resolve release revision" unless status.success?
    abort "benchmark gate did not pass" unless report.fetch("status") == "pass"
    abort "benchmark evidence is for a different revision" unless
      report.dig("source_revisions", "after") == revision.strip
    abort "benchmark evidence contains violations" unless report.fetch("violations").empty?
  rescue JSON::ParserError, KeyError, Errno::ENOENT => error
    abort "invalid benchmark evidence: #{error.message}"
  end

  desc "Run every deterministic release gate except the environment-specific benchmark comparison"
  task check: %w[release:clean generated conformance fuzz security package]
end

release_prerequisites = Rake::Task[:release].prerequisites
release_prerequisites.unshift("release:benchmark") unless release_prerequisites.include?("release:benchmark")
release_prerequisites.unshift("release:check") unless release_prerequisites.include?("release:check")

task default: :spec
