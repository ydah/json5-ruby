#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"

before = JSON.parse(File.read(ARGV.fetch(0)))
after = JSON.parse(File.read(ARGV.fetch(1)))
ratio = after.fetch("median_seconds") / before.fetch("median_seconds")
allocation_ratio = after.fetch("median_allocated_objects").to_f / before.fetch("median_allocated_objects")
puts JSON.pretty_generate(
  "throughput_ratio" => 1.0 / ratio,
  "allocation_ratio" => allocation_ratio,
  "before_median_seconds" => before.fetch("median_seconds"),
  "after_median_seconds" => after.fetch("median_seconds")
)
