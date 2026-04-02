# frozen_string_literal: true

require "open3"

module Itapi
  # Runs `git blame --porcelain` in a background thread and calls back
  # with "author · date" to show in the status bar.
  #
  # Debounced by DEBOUNCE_MS to avoid hammering git on every cursor move.
  #
  # Usage:
  #   blame = GitBlame.new { |text| status_label.text = text }
  #   blame.request(file_path, line_number)  # 1-based line number
  #   blame.cancel  # call when switching files/tabs
  class GitBlame
    DEBOUNCE_MS = 800

    def initialize(&callback)
      @callback   = callback
      @timer_id   = nil
      @current_path = nil
      @current_line = nil
    end

    # Schedule a blame lookup. Cancels any pending timer first (debounce).
    def request(file_path, line_number)
      cancel_timer

      @current_path = file_path
      @current_line = line_number

      return unless file_path && File.exist?(file_path)

      @timer_id = GLib::Timeout.add(DEBOUNCE_MS) do
        @timer_id = nil
        run_blame_async(@current_path, @current_line)
        false # Don't repeat
      end
    end

    def cancel
      cancel_timer
      @current_path = nil
      @current_line = nil
    end

    private

    def cancel_timer
      return unless @timer_id

      GLib::Source.remove(@timer_id)
      @timer_id = nil
    end

    def run_blame_async(file_path, line_number)
      path = file_path.dup
      line = line_number

      Thread.new do
        result = blame_info(path, line)
        GLib::Idle.add do
          @callback&.call(result)
          false
        end
      end
    rescue StandardError
      # Thread creation failure is non-fatal
    end

    def blame_info(file_path, line_number)
      dir = File.dirname(file_path)
      out, _err, status = Open3.capture3(
        "git", "-C", dir,
        "blame", "--porcelain",
        "-L", "#{line_number},#{line_number}",
        file_path
      )

      return "" unless status.success? && !out.empty?

      author = nil
      date   = nil
      out.each_line do |ln|
        if ln.start_with?("author ")
          author = ln[7..].strip
        elsif ln.start_with?("author-time ")
          ts   = ln[12..].strip.to_i
          date = begin
            Time.at(ts).strftime("%Y-%m-%d")
          rescue StandardError
            nil
          end
        end
        break if author && date
      end

      if author && author != "Not Committed Yet"
        "#{author} · #{date}"
      else
        ""
      end
    rescue StandardError
      ""
    end
  end
end
