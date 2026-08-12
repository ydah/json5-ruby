# frozen_string_literal: true

module JSON5
  class ObjectValue
    Member = Data.define(:key, :value)

    attr_reader :members

    def initialize(members)
      @members = members.map { |key, value| Member.new(key, value) }.freeze
      freeze
    end

    def [](key)
      member = members.reverse_each.find { |candidate| candidate.key == key }
      member&.value
    end

    def each(&block)
      return enum_for(__method__) unless block
      members.each(&block)
    end

    def to_h
      members.to_h { |member| [member.key, member.value] }
    end
  end
end
