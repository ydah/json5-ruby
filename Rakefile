# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"

RSpec::Core::RakeTask.new(:spec)

RSpec::Core::RakeTask.new(:fuzz) do |task|
  task.pattern = "spec/fuzz_spec.rb"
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

task :conformance => :spec do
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
  task :check, [:before, :after, :max_regression] do |_task, arguments|
    before = arguments[:before]
    after = arguments[:after]
    max_regression = arguments[:max_regression]
    abort 'usage: rake "benchmark:check[BEFORE.json,AFTER.json,MAX_PERCENT]"' unless before && after && max_regression

    ruby "benchmark/compare.rb", "--max-regression=#{max_regression}", before, after
  end
end

namespace :release do
  desc "Run every deterministic release gate except the environment-specific benchmark comparison"
  task check: %w[generated conformance fuzz security package]
end

task default: :spec
