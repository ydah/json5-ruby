# frozen_string_literal: true

module JSON5
  class Diagnostic
    attr_reader :severity, :code, :message, :filename, :byte_offset,
      :end_byte_offset, :line, :column

    def initialize(code:, message:, severity: :warning, filename: nil,
                   byte_offset: nil, end_byte_offset: nil, line: nil,
                   column: nil)
      @severity = severity.to_sym
      @code = code.to_s.dup.freeze
      @message = message.to_s.dup.freeze
      @filename = filename.nil? ? nil : filename.to_s.dup.freeze
      @byte_offset = byte_offset
      @end_byte_offset = end_byte_offset
      @line = line
      @column = column
      freeze
    end

    def to_h
      {
        severity: severity,
        code: code,
        message: message,
        filename: filename,
        byte_offset: byte_offset,
        end_byte_offset: end_byte_offset,
        line: line,
        column: column
      }
    end
  end

  class DiagnosticSink
    def self.build(target, filename: nil)
      new(target, filename: filename)
    end

    def self.write_default_warning(diagnostic)
      Warning.warn("#{diagnostic.message} (#{diagnostic.code})\n")
    end

    def initialize(target, filename: nil)
      @target = target
      @filename = filename
    end

    def emit(code:, message:, byte_offset:, end_byte_offset:, line: nil, column: nil)
      diagnostic = Diagnostic.new(
        code: code,
        message: message,
        filename: @filename,
        byte_offset: byte_offset,
        end_byte_offset: end_byte_offset,
        line: line,
        column: column
      )
      if @target.is_a?(Array)
        @target << diagnostic
      elsif @target.respond_to?(:call)
        @target.call(diagnostic)
      elsif @target != :ignore
        self.class.write_default_warning(diagnostic)
      end
      diagnostic
    end
  end
end
