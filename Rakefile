# frozen_string_literal: true

require "bundler/gem_tasks"
require "json"
require "open3"
require "rspec/core/rake_task"
require_relative "script/git_tree_verifier"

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
  desc "Verify benchmark code and fixtures against the pinned trusted builder"
  task :builder do
    ruby "script/check_trusted_benchmark_builder"
  end

  desc "Verify deterministic benchmark fixtures"
  task :fixtures do
    ruby "script/check_benchmark_fixtures"
  end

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
    GitTreeVerifier.verify!(root)
  rescue GitTreeVerifier::VerificationError => error
    abort "release worktree does not match HEAD: #{error.message}"
  end

  desc "Require passing stable-runner benchmark evidence for the exact release commit"
  task :benchmark do
    evidence_path = ENV["JSON5_BENCHMARK_EVIDENCE"]
    abort "set JSON5_BENCHMARK_EVIDENCE to the attested benchmark evidence archive" unless evidence_path
    ruby "script/check_benchmark_archive", evidence_path
  end

  desc "Run every deterministic release gate except the environment-specific benchmark comparison"
  task check: %w[release:clean spec generated conformance fuzz security package benchmark:builder benchmark:fixtures]
end

release_prerequisites = Rake::Task[:release].prerequisites
release_prerequisites.unshift("release:benchmark") unless release_prerequisites.include?("release:benchmark")
release_prerequisites.unshift("release:check") unless release_prerequisites.include?("release:check")
%w[release:source_control_push release:rubygem_push].each do |task_name|
  Rake::Task[task_name].enhance(%w[release:check release:benchmark])
end

task default: :spec
