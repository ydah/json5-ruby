# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"

RSpec::Core::RakeTask.new(:spec)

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

task default: :spec
