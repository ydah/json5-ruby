# frozen_string_literal: true

module JSON5
  class Limits
    ATTRIBUTES = %i[
      max_input_bytes
      max_depth
      max_string_code_units
      max_number_bytes
      max_comment_bytes
      max_container_entries
    ].freeze

    attr_reader(*ATTRIBUTES)

    def initialize(max_input_bytes: 64 * 1024 * 1024, max_depth: 512,
                   max_string_code_units: 16 * 1024 * 1024,
                   max_number_bytes: 1 * 1024 * 1024,
                   max_comment_bytes: 16 * 1024 * 1024,
                   max_container_entries: 10_000_000)
      values = {
        max_input_bytes: max_input_bytes,
        max_depth: max_depth,
        max_string_code_units: max_string_code_units,
        max_number_bytes: max_number_bytes,
        max_comment_bytes: max_comment_bytes,
        max_container_entries: max_container_entries
      }
      values.each do |name, value|
        next if value.nil?
        unless value.is_a?(Integer) && value >= 0
          raise ArgumentError, "#{name} must be non-negative"
        end
      end
      values.each { |name, value| instance_variable_set("@#{name}", value) }
      freeze
    end

    def self.default
      @default ||= new
    end

    def self.unbounded
      @unbounded ||= new(**ATTRIBUTES.to_h { |name| [name, nil] })
    end
  end
end
