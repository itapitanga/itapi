# frozen_string_literal: true

require "open3"

module Itapi
  # Parses `git diff --unified=0` and applies source marks to the gutter
  # to indicate added (+), modified (~) and removed (-) lines.
  #
  # Usage:
  #   gutter = GitGutter.new(editor)
  #   gutter.refresh(file_path)
  class GitGutter
    MARK_ADDED    = "git-added"
    MARK_MODIFIED = "git-modified"
    MARK_REMOVED  = "git-removed"

    def initialize(editor)
      @editor = editor
      @view   = editor.view
      @buffer = editor.buffer
      @initialized = false
    end

    # Re-run git diff and repaint marks. Safe to call when file_path is nil.
    def refresh(file_path)
      return unless file_path && File.exist?(file_path)

      dir = File.dirname(file_path)
      return unless git_repo?(dir)

      ensure_mark_attributes
      clear_marks

      diff = run_git_diff(dir, file_path)
      return if diff.nil? || diff.empty?

      hunks = parse_diff(diff)
      hunks.each do |hunk|
        apply_hunk(hunk)
      end
    end

    private

    def git_repo?(dir)
      # Walk up to find .git
      d = dir
      loop do
        return true if File.exist?(File.join(d, ".git"))

        parent = File.dirname(d)
        break if parent == d

        d = parent
      end
      false
    end

    def run_git_diff(dir, file_path)
      out, _err, status = Open3.capture3(
        "git", "-C", dir, "diff", "--unified=0", "--no-color", file_path
      )
      status.success? || out.length.positive? ? out : nil
    rescue StandardError
      nil
    end

    # Returns array of { type: :added/:modified/:removed, start_line: N, count: N }
    # Line numbers are 1-based (from git diff), converted to 0-based for GTK.
    def parse_diff(diff)
      hunks = []
      diff.each_line do |line|
        # e.g. @@ -10,3 +15,2 @@  or  @@ -10 +15 @@
        next unless line.start_with?("@@")

        m = line.match(/@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/)
        next unless m

        m[1].to_i
        old_count = m[2] ? m[2].to_i : 1
        new_start = m[3].to_i
        new_count = m[4] ? m[4].to_i : 1

        if new_count.zero?
          # Lines were removed (deletion-only hunk)
          # Show '-' mark at the line before deletion (or line 1)
          mark_line = [new_start, 1].max
          hunks << { type: :removed, start_line: mark_line, count: 1 }
        elsif old_count.zero?
          # Lines were added (insertion-only hunk)
          hunks << { type: :added, start_line: new_start, count: new_count }
        else
          # Lines were modified
          hunks << { type: :modified, start_line: new_start, count: new_count }
        end
      end
      hunks
    end

    def apply_hunk(hunk)
      type       = hunk[:type]
      start_line = hunk[:start_line] - 1 # 0-based
      count      = hunk[:count]
      mark_name  = mark_name_for(type)

      total_lines = @buffer.line_count
      count.times do |i|
        ln = start_line + i
        break if ln >= total_lines

        iter = @buffer.get_iter_at(line: ln, line_offset: 0)
        @buffer.create_source_mark(nil, mark_name, iter)
      end
    rescue StandardError
      # Don't crash if buffer state is inconsistent
    end

    def mark_name_for(type)
      case type
      when :added    then MARK_ADDED
      when :modified then MARK_MODIFIED
      when :removed  then MARK_REMOVED
      end
    end

    def clear_marks
      [MARK_ADDED, MARK_MODIFIED, MARK_REMOVED].each do |cat|
        @buffer.remove_source_marks(@buffer.start_iter, @buffer.end_iter, cat)
      end
    rescue StandardError
      # Ignore if marks don't exist yet
    end

    def ensure_mark_attributes
      return if @initialized

      @initialized = true

      begin
        @view.show_line_marks = true

        setup_mark_attr(MARK_ADDED,    "#28a745")  # green
        setup_mark_attr(MARK_MODIFIED, "#007acc")  # blue
        setup_mark_attr(MARK_REMOVED,  "#dc3545")  # red
      rescue StandardError
        # GtkSource::MarkAttributes may not be available in all builds
      end
    end

    def setup_mark_attr(category, color)
      return unless defined?(GtkSource::MarkAttributes)

      attr = GtkSource::MarkAttributes.new
      rgba = Gdk::RGBA.new
      rgba.parse(color)
      attr.background = rgba
      @view.set_mark_attributes(category, attr, 1)
    rescue StandardError
      # Ignore
    end
  end
end
