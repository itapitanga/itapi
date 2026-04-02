# frozen_string_literal: true

require "set"

module Itapi
  # Sidebar file-tree widget backed by a Gtk::TreeStore with lazy directory expansion.
  class FileTree
    COL_ICON = 0
    COL_NAME = 1
    COL_PATH = 2

    # Sentinel value stored in dummy children so we can detect unexpanded dirs.
    # Must not be a valid filesystem path — two consecutive NUL-free separators
    # make this impossible to exist on any real filesystem.
    DUMMY = "//itapi-dummy//"

    ICON_MAP = {
      ".rb" => "💎", ".py" => "🐍", ".js" => "JS", ".ts" => "TS",
      ".jsx" => "⚛", ".tsx" => "⚛", ".html" => "🌐", ".htm" => "🌐",
      ".css" => "🎨", ".scss" => "🎨", ".json" => "{}", ".yml" => "⚙",
      ".yaml" => "⚙",  ".md"    => "✎",  ".txt"  => "✎",   ".sh"   => "⚙",
      ".bash" => "⚙",  ".c"     => "C",  ".cpp"  => "C+",  ".h"    => "H",
      ".rs" => "🦀", ".go" => "GO", ".java" => "☕", ".kt" => "KT",
      ".swift" => "SW", ".lua" => "LU", ".toml" => "⚙", ".xml" => "XM",
      ".sql" => "SQ", ".lock" => "🔒", ".png" => "🖼", ".jpg" => "🖼",
      ".jpeg" => "🖼", ".gif" => "🖼", ".svg" => "🖼", ".pdf" => "📄"
    }.freeze

    IGNORED = Set.new(%w[
                        .git .svn .hg node_modules vendor .bundle __pycache__
                        .cache dist build AppDir .sass-cache coverage tmp log
                      ]).freeze

    attr_reader :widget

    def initialize(window, tab_manager)
      @window      = window
      @tab_manager = tab_manager
      @root_path   = nil
      build_widget
    end

    # Set or change the root directory. No-op if root is unchanged.
    def set_root(path)
      dir = File.directory?(path) ? path : File.dirname(path)
      return if dir == @root_path

      @root_path = dir
      populate
    end

    def refresh
      populate if @root_path
    end

    def toggle
      @widget.visible? ? @widget.hide : @widget.show_all
    end

    def visible?
      @widget.visible?
    end

    private

    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize, Metrics/PerceivedComplexity
    def build_widget
      @store = Gtk::TreeStore.new(String, String, String)

      @tree_view = Gtk::TreeView.new(@store)
      @tree_view.headers_visible = false
      @tree_view.enable_tree_lines = true
      @tree_view.style_context.add_class("file-tree")

      icon_renderer = Gtk::CellRendererText.new
      name_renderer = Gtk::CellRendererText.new
      name_renderer.ellipsize = :end

      col = Gtk::TreeViewColumn.new
      col.pack_start(icon_renderer, false)
      col.pack_start(name_renderer, true)
      col.add_attribute(icon_renderer, "text", COL_ICON)
      col.add_attribute(name_renderer, "text", COL_NAME)
      @tree_view.append_column(col)

      # Show full path as tooltip on hover
      @tree_view.has_tooltip = true
      @tree_view.signal_connect("query-tooltip") do |tv, x, y, _kb, tooltip|
        result = tv.get_path_at_pos(x, y)
        if result && (tp = result[0])
          iter = @store.get_iter(tp)
          full = iter&.get_value(COL_PATH)
          if full && full != DUMMY
            tooltip.text = full
            next true
          end
        end
        false
      end

      # Lazy-load directory children on first expand
      @tree_view.signal_connect("row-expanded") do |_tv, iter, _tp|
        child = iter.first_child
        if child&.get_value(COL_PATH) == DUMMY
          @store.remove(child)
          add_dir(iter.get_value(COL_PATH), iter)
        end
      end

      # Double-click / Enter: expand/collapse dirs, open files
      @tree_view.signal_connect("row-activated") do |tv, tp, _col|
        iter = @store.get_iter(tp)
        full = iter&.get_value(COL_PATH)
        next unless full && full != DUMMY

        if File.directory?(full)
          if tv.row_expanded?(tp)
            tv.collapse_row(tp)
          else
            tv.expand_row(tp, false)
          end
        elsif File.file?(full)
          @window.open_file(full)
        end
      end

      sw = Gtk::ScrolledWindow.new
      sw.set_policy(:never, :automatic)
      sw.set_size_request(200, -1)
      sw.style_context.add_class("file-tree-scroll")
      sw.add(@tree_view)
      @widget = sw
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize, Metrics/PerceivedComplexity

    def populate
      @store.clear
      return unless @root_path && File.directory?(@root_path)

      add_dir(@root_path, nil)
      expand_top_level
    end

    # Expand every top-level directory so the project is open by default.
    def expand_top_level
      iter = @store.iter_first
      return unless iter

      idx = 0
      loop do
        full = iter.get_value(COL_PATH)
        @tree_view.expand_row(Gtk::TreePath.new(idx.to_s), false) if full && full != DUMMY && File.directory?(full)
        idx += 1
        break unless iter.next!
      end
    end

    def add_dir(dir_path, parent_iter)
      entries = safe_entries(dir_path)
      dirs  = entries.select { |e| File.directory?(File.join(dir_path, e)) }.sort
      files = entries.reject { |e| File.directory?(File.join(dir_path, e)) }.sort

      (dirs + files).each do |name|
        full = File.join(dir_path, name)
        iter = @store.append(parent_iter)

        if File.directory?(full)
          iter.set_value(COL_ICON, "📁")
          iter.set_value(COL_NAME, name)
          iter.set_value(COL_PATH, full)
          # Placeholder child so GTK shows the expand arrow
          dummy = @store.append(iter)
          dummy.set_value(COL_ICON, "")
          dummy.set_value(COL_NAME, "")
          dummy.set_value(COL_PATH, DUMMY)
        else
          ext = File.extname(name).downcase
          iter.set_value(COL_ICON, ICON_MAP.fetch(ext, "📄"))
          iter.set_value(COL_NAME, name)
          iter.set_value(COL_PATH, full)
        end
      end
    end

    def safe_entries(dir_path)
      Dir.entries(dir_path).reject do |e|
        e == "." || e == ".." || e.start_with?(".") || IGNORED.include?(e)
      end
    rescue Errno::EACCES, Errno::ENOENT
      []
    end
  end
end
