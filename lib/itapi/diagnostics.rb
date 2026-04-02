# frozen_string_literal: true

module Itapi
  # Applies LSP diagnostic underline tags to a GtkSource::Buffer.
  # Errors get a red squiggle-style background; warnings get yellow.
  #
  # Usage:
  #   diag = Diagnostics.new(buffer)
  #   diag.apply(diagnostics_array)   # from textDocument/publishDiagnostics
  #   diag.clear
  class Diagnostics
    TAG_ERROR   = "lsp-error"
    TAG_WARNING = "lsp-warning"
    TAG_INFO    = "lsp-info"

    def initialize(buffer)
      @buffer = buffer
      @tags_created = false
    end

    # diagnostics: array of LSP Diagnostic objects (already parsed from JSON)
    def apply(diagnostics)
      ensure_tags
      clear

      return if diagnostics.nil? || diagnostics.empty?

      diagnostics.each do |diag|
        apply_diagnostic(diag)
      end
    rescue StandardError
      # Don't crash on diagnostic application failure
    end

    def clear
      begin
        @buffer.remove_tag_by_name(TAG_ERROR, @buffer.start_iter, @buffer.end_iter)
      rescue StandardError
        nil
      end
      begin
        @buffer.remove_tag_by_name(TAG_WARNING, @buffer.start_iter, @buffer.end_iter)
      rescue StandardError
        nil
      end
      begin
        @buffer.remove_tag_by_name(TAG_INFO, @buffer.start_iter, @buffer.end_iter)
      rescue StandardError
        nil
      end
    end

    private

    # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    def apply_diagnostic(diag)
      range = diag["range"] || diag[:range]
      return unless range

      start_pos = range["start"] || range[:start]
      end_pos   = range["end"]   || range[:end]
      return unless start_pos && end_pos

      start_line = (start_pos["line"] || start_pos[:line]).to_i
      start_char = (start_pos["character"] || start_pos[:character]).to_i
      end_line   = (end_pos["line"] || end_pos[:line]).to_i
      end_char   = (end_pos["character"] || end_pos[:character]).to_i

      total = @buffer.line_count
      return if start_line >= total

      # Clamp to buffer bounds
      start_line = start_line.clamp(0, total - 1)
      end_line   = end_line.clamp(0, total - 1)

      s_iter = @buffer.get_iter_at(line: start_line, line_offset: 0)
      e_iter = @buffer.get_iter_at(line: end_line,   line_offset: 0)

      # Move to character offset safely
      start_char.times { break unless s_iter.forward_char }
      end_char.times   { break unless e_iter.forward_char }

      # Severity: 1=Error, 2=Warning, 3=Info, 4=Hint
      severity = diag["severity"] || diag[:severity] || 1
      tag_name = case severity
                 when 1 then TAG_ERROR
                 when 2 then TAG_WARNING
                 else        TAG_INFO
                 end

      @buffer.apply_tag_by_name(tag_name, s_iter, e_iter)
    rescue StandardError
      # Individual diagnostic failure is non-fatal
    end
    # rubocop:enable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

    def ensure_tags
      return if @tags_created

      @tags_created = true

      create_tag(TAG_ERROR,   background: "#3d1515", underline: :single)
      create_tag(TAG_WARNING, background: "#2d2d00", underline: :single)
      create_tag(TAG_INFO,    background: "#1a2a3a", underline: :single)
    end

    def create_tag(name, background:, underline:)
      tag = @buffer.create_tag(name)
      return unless tag

      tag.background = background
      tag.underline  = underline
    rescue StandardError
      # Tag creation is cosmetic — ignore failures
    end
  end
end
