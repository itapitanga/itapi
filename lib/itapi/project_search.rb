# frozen_string_literal: true

require "open3"

module Itapi
  # Modal project-wide search (Ctrl+Shift+F).
  # Uses ripgrep if available, falls back to grep.
  # Shows filename, line number, and context per result.
  # Clicking or pressing Enter opens the file at the matching line.
  class ProjectSearch
    MAX_RESULTS = 200

    def initialize(window, tab_manager)
      @window      = window
      @tab_manager = tab_manager
    end

    def show
      @root   = detect_project_root
      @dialog = nil
      build_dialog
      @dialog.present
    end

    private

    # ── Project root detection ─────────────────────────────────────────────────

    def detect_project_root
      current_path = @tab_manager.current_file_manager&.current_path
      dir = current_path ? File.dirname(File.expand_path(current_path)) : Dir.pwd

      candidate = dir
      home = File.expand_path("~")
      loop do
        return candidate if File.exist?(File.join(candidate, ".git"))

        parent = File.dirname(candidate)
        break if parent == candidate || candidate == home || candidate == "/"

        candidate = parent
      end
      dir
    end

    # ── Backend search ─────────────────────────────────────────────────────────

    def search(query)
      return [] if query.strip.empty?

      if ripgrep_available?
        run_ripgrep(query)
      else
        run_grep(query)
      end
    rescue StandardError
      []
    end

    def ripgrep_available?
      @ripgrep_available ||= system("which rg > /dev/null 2>&1")
    end

    def run_ripgrep(query)
      out, _err, _status = Open3.capture3(
        "rg", "--vimgrep", "--no-heading", "--max-count=1",
        "--smart-case", "--max-filesize=1M",
        query, @root
      )
      parse_vimgrep(out)
    rescue StandardError
      []
    end

    def run_grep(query)
      out, _err, _status = Open3.capture3(
        "grep", "-rn", "--include=*", "-m", "1",
        "--binary-files=without-match",
        query, @root
      )
      parse_grep(out)
    rescue StandardError
      []
    end

    # vimgrep format: file:line:col:text
    def parse_vimgrep(output)
      results = []
      output.each_line do |line|
        # Handle Windows-style paths on Linux too: file:line:col:text
        # Split carefully: path may contain colons on weird systems
        parts = line.chomp.split(":", 4)
        next if parts.length < 4

        # On Linux absolute paths start with /, so parts[0] is the path
        # But rg on Linux gives: /abs/path:line:col:text
        file = parts[0]
        lineno = parts[1].to_i
        text   = parts[3].strip

        next if lineno.zero?
        next unless File.exist?(file)

        rel = file.start_with?("#{@root}/") ? file[(@root.length + 1)..] : file
        results << { file: file, rel: rel, line: lineno, text: text }
        break if results.length >= MAX_RESULTS
      end
      results
    end

    # grep -rn format: file:line:text
    def parse_grep(output)
      results = []
      output.each_line do |line|
        # grep -rn: /path/to/file:42:matched line content
        # Split on first two colons
        colon1 = line.index(":")
        next unless colon1

        colon2 = line.index(":", colon1 + 1)
        next unless colon2

        file   = line[0...colon1]
        lineno = line[(colon1 + 1)...colon2].to_i
        text   = line[(colon2 + 1)..].chomp.strip

        next if lineno.zero?
        next unless File.exist?(file)

        rel = file.start_with?("#{@root}/") ? file[(@root.length + 1)..] : file
        results << { file: file, rel: rel, line: lineno, text: text }
        break if results.length >= MAX_RESULTS
      end
      results
    end

    # ── Dialog ─────────────────────────────────────────────────────────────────

    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    def build_dialog
      @dialog = Gtk::Window.new(:toplevel)
      @dialog.title = "Search in Project"
      @dialog.set_default_size(660, 480)
      @dialog.transient_for = @window
      @dialog.modal = true
      @dialog.skip_taskbar_hint = true
      @dialog.skip_pager_hint = true
      @dialog.style_context.add_class("palette-window")

      vbox = Gtk::Box.new(:vertical, 0)

      # Root label
      root_label = Gtk::Label.new(@root)
      root_label.xalign = 0.0
      root_label.ellipsize = :start
      root_label.style_context.add_class("finder-root-label")
      root_label.margin_top    = 6
      root_label.margin_bottom = 2
      root_label.margin_start  = 10
      root_label.margin_end    = 10

      # Search entry
      @entry = Gtk::SearchEntry.new
      @entry.placeholder_text = "Search in project… (Ctrl+Shift+F)"
      @entry.style_context.add_class("palette-entry")
      @entry.margin_top    = 4
      @entry.margin_bottom = 4
      @entry.margin_start  = 8
      @entry.margin_end    = 8

      # Result count label
      @count_label = Gtk::Label.new("")
      @count_label.xalign = 0.0
      @count_label.style_context.add_class("finder-root-label")
      @count_label.margin_start = 10
      @count_label.margin_bottom = 2

      # Results list
      scroll = Gtk::ScrolledWindow.new
      scroll.set_policy(:never, :automatic)
      scroll.expand = true

      @list = Gtk::ListBox.new
      @list.style_context.add_class("palette-list")
      @list.activate_on_single_click = false

      scroll.add(@list)

      # Debounce timer for search
      @search_timer = nil

      @entry.signal_connect("changed") do
        schedule_search(@entry.text)
      end

      @entry.signal_connect("key-press-event") do |_, event|
        case Gdk::Keyval.to_lower(event.keyval)
        when Gdk::Keyval::KEY_Down
          move_selection(:down)
          true
        when Gdk::Keyval::KEY_Up
          move_selection(:up)
          true
        when Gdk::Keyval::KEY_Return, Gdk::Keyval::KEY_KP_Enter
          open_selected
          true
        when Gdk::Keyval::KEY_Escape
          @dialog.destroy
          true
        end
      end

      @list.signal_connect("row-activated") do |_, row|
        open_row(row)
      end

      @dialog.signal_connect("key-press-event") do |_, event|
        @dialog.destroy if event.keyval == Gdk::Keyval::KEY_Escape
      end

      vbox.pack_start(root_label,    expand: false, fill: false, padding: 0)
      vbox.pack_start(@entry,        expand: false, fill: false, padding: 0)
      vbox.pack_start(@count_label,  expand: false, fill: false, padding: 0)
      vbox.pack_start(scroll,        expand: true,  fill: true,  padding: 0)

      @dialog.add(vbox)
      @dialog.show_all
      @entry.grab_focus
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize

    def schedule_search(query)
      if @search_timer
        GLib::Source.remove(@search_timer)
        @search_timer = nil
      end

      return populate_results([]) if query.strip.empty?

      @search_timer = GLib::Timeout.add(300) do
        @search_timer = nil
        results = search(query)
        populate_results(results)
        false
      end
    end

    def populate_results(results)
      @list.children.each { |c| @list.remove(c) }

      if results.empty? && @entry.text.strip.empty?
        @count_label.text = ""
      elsif results.empty?
        @count_label.text = "No results"
      else
        suffix = results.length >= MAX_RESULTS ? " (limited)" : ""
        @count_label.text = "#{results.length} result#{"s" unless results.length == 1}#{suffix}"
      end

      results.each do |result|
        row = build_result_row(result)
        @list.add(row)
      end

      @list.show_all
      @list.select_row(@list.get_row_at_index(0)) unless results.empty?
    end

    # rubocop:disable Metrics/AbcSize
    def build_result_row(result)
      row = Gtk::ListBoxRow.new
      row.style_context.add_class("palette-row")
      row.instance_variable_set(:@search_result, result)

      box = Gtk::Box.new(:vertical, 0)
      box.margin_top    = 4
      box.margin_bottom = 4
      box.margin_start  = 12
      box.margin_end    = 12

      # Filename + line number on first line
      header_box = Gtk::Box.new(:horizontal, 8)

      filename_lbl = Gtk::Label.new(File.basename(result[:file]))
      filename_lbl.xalign = 0.0
      filename_lbl.style_context.add_class("finder-filename")
      filename_lbl.expand = true

      line_lbl = Gtk::Label.new(":#{result[:line]}")
      line_lbl.xalign = 1.0
      line_lbl.style_context.add_class("palette-keys")

      header_box.pack_start(filename_lbl, expand: true,  fill: true,  padding: 0)
      header_box.pack_start(line_lbl,     expand: false, fill: false, padding: 0)

      # Directory on second line
      dir_lbl = Gtk::Label.new(File.dirname(result[:rel]) == "." ? "" : File.dirname(result[:rel]))
      dir_lbl.xalign = 0.0
      dir_lbl.style_context.add_class("finder-dir")

      # Context text on third line
      ctx_lbl = Gtk::Label.new(result[:text].length > 80 ? "#{result[:text][0..79]}…" : result[:text])
      ctx_lbl.xalign = 0.0
      ctx_lbl.style_context.add_class("search-result-text")

      box.pack_start(header_box, expand: false, fill: false, padding: 0)
      box.pack_start(dir_lbl,    expand: false, fill: false, padding: 0) unless dir_lbl.text.empty?
      box.pack_start(ctx_lbl,    expand: false, fill: false, padding: 0)

      row.add(box)
      row
    end
    # rubocop:enable Metrics/AbcSize

    def move_selection(dir)
      rows    = @list.children.select(&:visible?)
      current = @list.selected_row
      idx     = current ? rows.index(current) : -1
      next_idx = dir == :down ? [idx + 1, rows.length - 1].min : [idx - 1, 0].max
      @list.select_row(rows[next_idx])
    end

    def open_selected
      open_row(@list.selected_row || @list.children.first)
    end

    def open_row(row)
      return unless row

      result = row.instance_variable_get(:@search_result)
      return unless result

      @dialog.destroy
      @window.open_file_at_line(result[:file], result[:line])
    end
  end
end
