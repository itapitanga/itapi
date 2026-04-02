# frozen_string_literal: true

module Itapi
  # Ctrl+P fuzzy file finder — walks the project tree and filters by typed query.
  class FileFinder
    MAX_FILES = 3_000
    IGNORE_DIRS = %w[.git node_modules vendor .bundle packaging/AppDir __pycache__ .svn].freeze

    def initialize(window, tab_manager)
      @window      = window
      @tab_manager = tab_manager
    end

    def show
      @root   = detect_project_root
      @files  = scan_files(@root)
      @dialog = nil
      build_dialog
      @dialog.present
    end

    private

    def detect_project_root
      current_path = @tab_manager.current_file_manager&.current_path
      dir = current_path ? File.dirname(File.expand_path(current_path)) : Dir.pwd

      # Walk up looking for .git marker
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

    def scan_files(root)
      files = []
      scan_dir(root, root, files)
      files
    end

    def scan_dir(base, current, files)
      return if files.length >= MAX_FILES

      Dir.each_child(current) do |name|
        full = File.join(current, name)
        rel  = full.sub("#{base}/", "")
        if File.directory?(full)
          next if IGNORE_DIRS.any? { |ig| name == ig || rel.start_with?("#{ig}/") }

          scan_dir(base, full, files)
        elsif File.file?(full)
          files << rel
          break if files.length >= MAX_FILES
        end
      end
    rescue Errno::EACCES, Errno::EPERM
      # Skip unreadable directories
    end

    def score(query, text)
      return 1 if query.empty?

      q = query.downcase
      t = text.downcase

      # Subsequence matching with consecutive-character bonus
      qi       = 0
      points   = 0
      last_pos = -2

      t.each_char.with_index do |c, i|
        next unless c == q[qi]

        points   += 1
        points   += 3 if i == last_pos + 1 # consecutive bonus
        points   += 2 if i.zero? # start-of-string bonus
        # Bonus when match is at start of filename component
        points   += 2 if i.positive? && t[i - 1] == "/"
        last_pos  = i
        qi       += 1
        break if qi >= q.length
      end

      qi >= q.length ? points : 0
    end

    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    def build_dialog
      @dialog = Gtk::Window.new(:toplevel)
      @dialog.title = "Open File"
      @dialog.set_default_size(600, 400)
      @dialog.transient_for = @window
      @dialog.modal = true
      @dialog.skip_taskbar_hint = true
      @dialog.skip_pager_hint = true
      @dialog.style_context.add_class("palette-window")

      vbox = Gtk::Box.new(:vertical, 0)

      # Header: root label
      root_label = Gtk::Label.new(@root)
      root_label.xalign = 0.0
      root_label.ellipsize = :start
      root_label.style_context.add_class("finder-root-label")
      root_label.margin_top    = 6
      root_label.margin_bottom = 2
      root_label.margin_start  = 10
      root_label.margin_end    = 10

      # Search entry
      entry = Gtk::SearchEntry.new
      entry.placeholder_text = "Search files…"
      entry.style_context.add_class("palette-entry")
      entry.margin_top    = 4
      entry.margin_bottom = 4
      entry.margin_start  = 8
      entry.margin_end    = 8

      # File list
      scroll = Gtk::ScrolledWindow.new
      scroll.set_policy(:never, :automatic)
      scroll.expand = true

      @list = Gtk::ListBox.new
      @list.style_context.add_class("palette-list")
      @list.activate_on_single_click = false

      populate_list("")
      scroll.add(@list)

      entry.signal_connect("changed") { populate_list(entry.text) }

      entry.signal_connect("key-press-event") do |_, event|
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

      vbox.pack_start(root_label, expand: false, fill: false, padding: 0)
      vbox.pack_start(entry,      expand: false, fill: false, padding: 0)
      vbox.pack_start(scroll,     expand: true,  fill: true,  padding: 0)

      @dialog.add(vbox)
      @dialog.show_all
      entry.grab_focus
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize

    # rubocop:disable Metrics/AbcSize
    def populate_list(query)
      @list.children.each { |c| @list.remove(c) }

      results = if query.strip.empty?
                  @files.first(50).map { |f| [1, f] }
                else
                  @files
                    .map    { |f| [score(query.strip, f), f] }
                    .select { |s, _| s.positive? }
                    .sort_by { |s, _| -s }
                    .first(50)
                end

      results.each_value do |path|
        row = Gtk::ListBoxRow.new
        row.style_context.add_class("palette-row")
        row.instance_variable_set(:@file_path, File.join(@root, path))

        box = Gtk::Box.new(:vertical, 0)
        box.margin_top    = 3
        box.margin_bottom = 3
        box.margin_start  = 12
        box.margin_end    = 12

        filename_lbl = Gtk::Label.new(File.basename(path))
        filename_lbl.xalign = 0.0
        filename_lbl.style_context.add_class("finder-filename")

        dir_lbl = Gtk::Label.new(File.dirname(path) == "." ? "" : File.dirname(path))
        dir_lbl.xalign = 0.0
        dir_lbl.style_context.add_class("finder-dir")

        box.pack_start(filename_lbl, expand: false, fill: false, padding: 0)
        box.pack_start(dir_lbl,      expand: false, fill: false, padding: 0) unless dir_lbl.text.empty?
        row.add(box)
        @list.add(row)
      end

      @list.show_all
      @list.select_row(@list.get_row_at_index(0))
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

      path = row.instance_variable_get(:@file_path)
      @dialog.destroy
      @tab_manager.open_in_current_or_new(path)
    end
  end
end
