# frozen_string_literal: true

require "open3"
require "uri"

require_relative "tab_manager"
require_relative "find_bar"
require_relative "command_palette"
require_relative "file_finder"
require_relative "file_tree"
require_relative "lang_selector"
require_relative "keybindings"
require_relative "git_gutter"
require_relative "git_blame"
require_relative "terminal_panel"
require_relative "lsp_client"
require_relative "autocomplete"
require_relative "diagnostics"
require_relative "project_search"

module Itapi
  # Main application window. Composes the editor, sidebar, terminal, and all UI panels.
  # rubocop:disable Metrics/ClassLength
  class Window < Gtk::ApplicationWindow
    APP_NAME = "itapi"

    attr_reader :tab_manager, :find_bar

    def initialize(app)
      super
      set_default_size(1200, 800)
      set_position(:center)

      @font_size        = Editor::FONT_SIZE_DEFAULT
      @tab_manager      = TabManager.new(self)
      @find_bar         = FindBar.new
      @command_palette  = CommandPalette.new(self, @tab_manager, @find_bar)
      @file_finder      = FileFinder.new(self, @tab_manager)
      @file_tree        = FileTree.new(self, @tab_manager)
      @lang_selector    = LangSelector.new(self, @tab_manager)
      @minimap          = build_minimap
      @terminal_panel   = TerminalPanel.new
      @project_search   = ProjectSearch.new(self, @tab_manager)
      @lsp_manager      = LspManager.new
      @git_gutters      = {}.tap(&:compare_by_identity)   # editor => GitGutter
      @git_blame        = GitBlame.new { |text| on_blame_result(text) }
      @autocompletes    = {}.tap(&:compare_by_identity)   # editor => Autocomplete
      @diagnostics_map  = {}.tap(&:compare_by_identity)   # editor => Diagnostics

      build_header_bar
      build_status_bar
      build_layout
      apply_css

      @tab_manager.on_switch = method(:on_tab_switched)

      Keybindings.setup(self, @tab_manager, @find_bar, @command_palette,
                        @file_finder, @terminal_panel, @project_search)

      @tab_manager.new_tab

      update_title
      update_status_bar

      # Auto-populate sidebar if launched from inside a project directory
      init_sidebar_from_cwd

      # Sidebar is hidden by default — toggled with Ctrl+B or the header button
      signal_connect("realize") { @file_tree.widget.hide }
    end

    # ── Public interface ──────────────────────────────────────────────────────

    def update_title
      fm   = @tab_manager.current_file_manager
      path = fm&.current_path
      name = path ? File.basename(path) : "untitled"
      dot  = fm&.modified? ? " ●" : ""
      self.title = "#{APP_NAME} — #{name}#{dot}"
      update_breadcrumbs(path)
      return unless path

      root = find_project_root(path) || File.dirname(path)
      @file_tree.set_root(root)
    end

    def update_status_bar
      editor = @tab_manager.current_editor
      return unless editor

      buf   = editor.buffer
      iter  = buf.get_iter_at(offset: buf.cursor_position)
      line  = iter.line + 1
      col   = iter.line_offset + 1
      lang  = editor.current_language || "Plain Text"
      total = buf.line_count
      pct   = total.positive? ? ((iter.line * 100.0) / total).round : 0

      @pos_label&.text = "  Ln #{line}, Col #{col}  "
      @lang_btn&.label = "  #{lang}  "
      @pct_label&.text = "  #{pct}%  "
    end

    def show_command_palette  = @command_palette.show
    def show_file_finder      = @file_finder.show
    def show_lang_selector    = @lang_selector.show

    def toggle_sidebar
      @file_tree.toggle
      @sidebar_btn&.set_active(@file_tree.visible?)
    end

    def toggle_terminal       = @terminal_panel.toggle
    def show_project_search   = @project_search.show

    # Open file at a specific line number (1-based). Used by ProjectSearch.
    def open_file_at_line(path, line)
      @tab_manager.open_in_current_or_new(path)
      # Jump to line after the file is loaded (buffer is ready)
      editor = @tab_manager.current_editor
      return unless editor

      GLib::Idle.add do
        jump_to_line(editor, line)
        false
      end
    end

    def zoom_in
      @font_size = [Editor::FONT_SIZE_MAX, @font_size + 1].min
      apply_font_size_all
    end

    def zoom_out
      @font_size = [Editor::FONT_SIZE_MIN, @font_size - 1].max
      apply_font_size_all
    end

    def zoom_reset
      @font_size = Editor::FONT_SIZE_DEFAULT
      apply_font_size_all
    end

    def toggle_wrap
      @tab_manager.current_editor&.toggle_wrap
    end

    def new_window
      win = Window.new(application)
      win.show_all
    end

    def open_file(path)
      @tab_manager.open_in_current_or_new(path)
    end

    # Open a directory as project root: populates the sidebar and sets the
    # window title to the folder name. Does NOT open a file chooser dialog.
    def open_directory(path)
      dir = File.expand_path(path)
      return unless File.directory?(dir)

      @file_tree.set_root(dir)
      root = find_project_root(dir) || dir
      @breadcrumb_label&.text = File.basename(root)
      self.title = "#{APP_NAME} — #{File.basename(root)}"
    end

    # Called by TabManager after a file is saved
    def on_file_saved(editor, path)
      refresh_git_gutter(editor, path)
      client = lsp_client_for_editor(editor, path)
      client&.did_save(path)
    rescue StandardError
      nil
    end

    # LSP: go to definition (F12)
    def lsp_go_to_definition
      with_lsp_cursor do |client, path, line, col|
        client.definition(path, line, col) do |locations|
          loc = locations&.first
          next unless loc

          target = uri_to_path(loc[:uri])
          open_file_at_line(target, loc[:line] + 1) if target && File.exist?(target)
        end
      end
    end

    # LSP: find all references (Shift+F12) — shows in project-search-style modal
    def lsp_find_references
      with_lsp_cursor do |client, path, line, col|
        client.references(path, line, col) do |locations|
          show_references_panel(locations)
        end
      end
    end

    # LSP: hover documentation — shows a small popover tooltip
    def lsp_hover
      with_lsp_cursor do |client, path, line, col|
        client.hover(path, line, col) do |text|
          show_hover_popup(text) if text && !text.strip.empty?
        end
      end
    end

    # Trigger LSP completion at current cursor position
    def trigger_completion
      editor = @tab_manager.current_editor
      return unless editor

      path = @tab_manager.current_file_manager&.current_path
      return unless path

      buf   = editor.buffer
      iter  = buf.get_iter_at(offset: buf.cursor_position)
      line  = iter.line
      col   = iter.line_offset
      lang  = editor.current_language
      root  = find_project_root(path) || File.dirname(path)

      client = @lsp_manager.client_for(lang, root) do |type, params|
        handle_lsp_notification(editor, type, params)
      end
      return unless client

      ac = autocomplete_for(editor)
      client.completion(path, line, col) do |result|
        items = extract_completion_items(result)
        ac.show(items) unless items.empty?
      end
    rescue StandardError
      # Non-fatal
    end

    def close_app
      return destroy unless @tab_manager.any_modified?

      destroy if @tab_manager.close_all_for_quit
    end

    private

    # ── Tab / cursor callbacks ────────────────────────────────────────────────

    def on_tab_switched(entry)
      update_title
      update_status_bar
      @find_bar.set_editor(entry&.editor)
      connect_cursor_signal(entry&.editor)
      view = entry&.editor&.view
      @minimap.set_view(view) if @minimap && view

      # Git gutter: refresh on tab switch
      path = entry&.file_manager&.current_path
      refresh_git_gutter(entry&.editor, path) if entry&.editor

      # Git blame: cancel previous request
      @git_blame.cancel
      update_blame_label("")

      # Notify LSP of newly active document
      notify_lsp_did_open(entry&.editor, path) if path
    end

    def connect_cursor_signal(editor)
      return unless editor

      editor.buffer.signal_connect("notify::cursor-position") do
        update_status_bar
        # Trigger git blame for current line (debounced)
        path = @tab_manager.current_file_manager&.current_path
        if path
          iter = editor.buffer.get_iter_at(offset: editor.buffer.cursor_position)
          @git_blame.request(path, iter.line + 1)
        end
      end
    end

    # ── Git gutter ────────────────────────────────────────────────────────────

    def refresh_git_gutter(editor, path)
      return unless editor

      gutter = @git_gutters[editor] ||= GitGutter.new(editor)
      begin
        Thread.new { gutter.refresh(path) }
      rescue StandardError
        nil
      end
    end

    # ── Git blame ─────────────────────────────────────────────────────────────

    def on_blame_result(text)
      update_blame_label(text)
    end

    def update_blame_label(text)
      @blame_label&.text = text.empty? ? "" : "  #{text}  "
    end

    # ── LSP helpers ───────────────────────────────────────────────────────────

    def notify_lsp_did_open(editor, path)
      return unless editor && path

      lang  = editor.current_language
      root  = find_project_root(path) || File.dirname(path)
      client = @lsp_manager.client_for(lang, root) do |type, params|
        handle_lsp_notification(editor, type, params)
      end
      return unless client

      text = editor.buffer.text
      client.did_open(path, text)
    rescue StandardError
      nil
    end

    def handle_lsp_notification(editor, type, params)
      return unless editor

      case type
      when :diagnostics
        diag_list = params&.dig("diagnostics") || []
        diagnostics_for(editor).apply(diag_list)
      end
    rescue StandardError
      nil
    end

    def autocomplete_for(editor)
      @autocompletes[editor] ||= Autocomplete.new(editor.view)
    end

    def diagnostics_for(editor)
      @diagnostics_map[editor] ||= Diagnostics.new(editor.buffer)
    end

    def lsp_client_for_editor(editor, path)
      lang = editor&.current_language
      root = find_project_root(path) || File.dirname(path)
      @lsp_manager.client_for(lang, root) do |type, params|
        handle_lsp_notification(editor, type, params)
      end
    rescue StandardError
      nil
    end

    def extract_completion_items(result)
      items = case result
              when Array then result
              when Hash  then result["items"] || []
              else []
              end
      items.map do |item|
        {
          label: item["label"] || item[:label] || "",
          kind: item["kind"] || item[:kind],
          insert_text: item["insertText"] || item[:insert_text] || item["label"] || item[:label]
        }
      end
    end

    # Jump editor view to a specific 1-based line number
    def jump_to_line(editor, line)
      buf   = editor.buffer
      total = buf.line_count
      ln    = (line - 1).clamp(0, total - 1)
      iter  = buf.get_iter_at(line: ln, line_offset: 0)
      buf.place_cursor(iter)
      editor.view.scroll_to_iter(iter, 0.1, true, 0.0, 0.3)
    rescue StandardError
      nil
    end

    # ── Font zoom helper ──────────────────────────────────────────────────────

    def apply_font_size_all
      @tab_manager.default_font_size = @font_size
      @tab_manager.each_editor { |e| e.set_font_size(@font_size) }
    end

    # ── Breadcrumbs ───────────────────────────────────────────────────────────

    def update_breadcrumbs(path)
      return @breadcrumb_label&.text = "untitled" unless path

      root = find_project_root(path)
      if root
        rel   = path.start_with?("#{root}/") ? path[(root.length + 1)..] : File.basename(path)
        parts = rel.split(File::SEPARATOR)
        @breadcrumb_label&.text = ([File.basename(root)] + parts).join("  /  ")
      else
        @breadcrumb_label&.text = File.basename(path)
      end
    end

    def init_sidebar_from_cwd
      root = find_project_root(Dir.pwd)
      return unless root

      @file_tree.set_root(root)
    end

    def find_project_root(path)
      dir = File.directory?(path) ? path : File.dirname(path)
      loop do
        return dir if File.exist?(File.join(dir, ".git"))

        parent = File.dirname(dir)
        break if parent == dir

        dir = parent
      end
      nil
    end

    # ── LSP: go-to-def / references / hover helpers ──────────────────────────

    # Yields (client, path, line, col) for the current cursor position.
    def with_lsp_cursor
      editor = @tab_manager.current_editor
      path   = @tab_manager.current_file_manager&.current_path
      return unless editor && path

      buf  = editor.buffer
      iter = buf.get_iter_at(offset: buf.cursor_position)
      client = lsp_client_for_editor(editor, path)
      return unless client

      yield client, path, iter.line, iter.line_offset
    rescue StandardError => _e
      nil
    end

    # Convert a file:// URI back to a local path.
    def uri_to_path(uri)
      return nil unless uri&.start_with?("file://")

      URI.decode_www_form_component(uri.sub("file://", ""))
    rescue StandardError
      nil
    end

    # Show find-references results in a simple modal (reuses palette styling).
    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    def show_references_panel(locations)
      return if locations.nil? || locations.empty?

      dialog = Gtk::Window.new(:toplevel)
      dialog.title = "References (#{locations.size})"
      dialog.set_default_size(600, 350)
      dialog.transient_for = self
      dialog.modal = true
      dialog.style_context.add_class("palette-window")

      list = Gtk::ListBox.new
      list.style_context.add_class("palette-list")
      list.activate_on_single_click = true

      locations.each do |loc|
        target = uri_to_path(loc[:uri])
        next unless target

        row  = Gtk::ListBoxRow.new
        row.style_context.add_class("palette-row")
        row.instance_variable_set(:@loc_data, loc.merge(path: target))

        box = Gtk::Box.new(:horizontal, 8)
        box.margin_start = 12
        box.margin_end = 12
        box.margin_top = 4
        box.margin_bottom = 4

        fname = Gtk::Label.new(File.basename(target))
        fname.xalign = 0.0
        fname.style_context.add_class("finder-filename")

        info = Gtk::Label.new("#{File.dirname(target).sub(Dir.home, "~")}  :#{loc[:line] + 1}")
        info.xalign = 1.0
        info.style_context.add_class("finder-dir")

        box.pack_start(fname, expand: true, fill: true, padding: 0)
        box.pack_end(info, expand: false, fill: false, padding: 0)
        row.add(box)
        list.add(row)
      end

      list.signal_connect("row-activated") do |_, row|
        data = row.instance_variable_get(:@loc_data)
        dialog.destroy
        open_file_at_line(data[:path], data[:line] + 1) if data
      end

      dialog.signal_connect("key-press-event") do |_, ev|
        dialog.destroy if ev.keyval == Gdk::Keyval::KEY_Escape
      end

      sw = Gtk::ScrolledWindow.new
      sw.set_policy(:never, :automatic)
      sw.expand = true
      sw.add(list)
      dialog.add(sw)
      dialog.show_all
      list.select_row(list.get_row_at_index(0))
    rescue StandardError => _e
      nil
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize

    # Show hover docs in a small popover above the cursor.
    def show_hover_popup(text)
      editor = @tab_manager.current_editor
      return unless editor

      # Trim markdown fence / excessive whitespace
      clean = text.gsub(/```\w*\n?/, "").strip.slice(0, 500)
      return if clean.empty?

      popover = Gtk::Popover.new(editor.view)
      popover.modal = false
      popover.position = :top

      lbl = Gtk::Label.new(clean)
      lbl.wrap = true
      lbl.max_width_chars = 60
      lbl.xalign = 0.0
      lbl.margin = 8
      lbl.style_context.add_class("hover-doc-label")
      popover.add(lbl)

      # Position above cursor
      buf  = editor.buffer
      iter = buf.get_iter_at(offset: buf.cursor_position)
      rect = editor.view.get_iter_location(iter)
      wx, wy = editor.view.buffer_to_window_coords(:widget, rect.x, rect.y)
      popover.set_pointing_to(Gdk::Rectangle.new(wx, wy, 1, 1))

      popover.show_all

      # Auto-dismiss after 6 seconds
      GLib::Timeout.add(6000) do
        begin
          popover.destroy
        rescue StandardError
          nil
        end
        false
      end
    rescue StandardError => _e
      nil
    end

    # ── Widget builders ───────────────────────────────────────────────────────

    def build_minimap
      return nil unless defined?(GtkSource::Map)

      map = GtkSource::Map.new
      map.set_size_request(100, -1)
      map
    rescue StandardError
      nil
    end

    # rubocop:disable Metrics/AbcSize
    def build_header_bar
      @header_bar = Gtk::HeaderBar.new
      @header_bar.show_close_button = true

      @breadcrumb_label = Gtk::Label.new("untitled")
      @breadcrumb_label.style_context.add_class("breadcrumbs")
      @breadcrumb_label.ellipsize = :start
      @header_bar.custom_title = @breadcrumb_label

      # Left: Sidebar toggle, then Open
      @sidebar_btn = Gtk::ToggleButton.new
      @sidebar_btn.add(Gtk::Label.new("☰"))
      @sidebar_btn.tooltip_text = "Toggle sidebar (Ctrl+B)"
      @sidebar_btn.style_context.add_class("sidebar-toggle-btn")
      @sidebar_btn.signal_connect("toggled") do
        @file_tree.toggle if @sidebar_btn.active? != @file_tree.visible?
      end
      @header_bar.pack_start(@sidebar_btn)

      open_btn = Gtk::Button.new(label: "Open")
      open_btn.style_context.add_class("suggested-action")
      open_btn.tooltip_text = "Open file (Ctrl+O)"
      open_btn.signal_connect("clicked") { @tab_manager.current_file_manager&.open_file }
      @header_bar.pack_start(open_btn)

      # Right: Save, New Tab, Command Palette
      save_btn = Gtk::Button.new(label: "Save")
      save_btn.tooltip_text = "Save (Ctrl+S)"
      save_btn.signal_connect("clicked") { @tab_manager.current_file_manager&.save_file }

      new_btn = Gtk::Button.new(label: "New Tab")
      new_btn.tooltip_text = "New tab (Ctrl+T)"
      new_btn.signal_connect("clicked") { @tab_manager.new_tab }

      palette_btn = Gtk::Button.new(label: "⌘")
      palette_btn.tooltip_text = "Command palette (Ctrl+Shift+P)"
      palette_btn.signal_connect("clicked") { @command_palette.show }

      @header_bar.pack_end(palette_btn)
      @header_bar.pack_end(save_btn)
      @header_bar.pack_end(new_btn)

      self.titlebar = @header_bar
    end
    # rubocop:enable Metrics/AbcSize

    def build_status_bar
      @status_bar = Gtk::Box.new(:horizontal, 0)
      @status_bar.style_context.add_class("status-bar")

      # Left: cursor position
      @pos_label = Gtk::Label.new("  Ln 1, Col 1  ")
      @pos_label.xalign = 0.0
      @pos_label.style_context.add_class("status-label")

      # Middle: git blame ("author · date")
      @blame_label = Gtk::Label.new("")
      @blame_label.xalign = 0.5
      @blame_label.style_context.add_class("status-blame-label")
      @blame_label.ellipsize = :end

      # Right: language (clickable), encoding, scroll %
      @lang_btn = Gtk::Button.new(label: "  Plain Text  ")
      @lang_btn.relief = :none
      @lang_btn.style_context.add_class("status-lang-btn")
      @lang_btn.tooltip_text = "Select Language"
      @lang_btn.signal_connect("clicked") { @lang_selector.show }

      @enc_label = Gtk::Label.new("  UTF-8  ")
      @enc_label.style_context.add_class("status-label")

      @pct_label = Gtk::Label.new("  0%  ")
      @pct_label.style_context.add_class("status-label")

      spacer = Gtk::Box.new(:horizontal, 0)

      @status_bar.pack_start(@pos_label,   expand: false, fill: false, padding: 0)
      @status_bar.pack_start(@blame_label, expand: false, fill: false, padding: 0)
      @status_bar.pack_start(spacer,       expand: true,  fill: true,  padding: 0)
      @status_bar.pack_end(@pct_label,     expand: false, fill: false, padding: 0)
      @status_bar.pack_end(@enc_label,     expand: false, fill: false, padding: 0)
      @status_bar.pack_end(@lang_btn,      expand: false, fill: false, padding: 0)
    end

    def build_layout
      # Horizontal area: sidebar | notebook (| minimap)
      main_area = Gtk::Box.new(:horizontal, 0)
      main_area.pack_start(@file_tree.widget,      expand: false, fill: false, padding: 0)
      main_area.pack_start(@tab_manager.notebook,  expand: true,  fill: true,  padding: 0)
      main_area.pack_end(@minimap, expand: false, fill: false, padding: 0) if @minimap

      vbox = Gtk::Box.new(:vertical, 0)
      vbox.pack_start(main_area,                expand: true,  fill: true,  padding: 0)
      vbox.pack_start(@find_bar.widget,         expand: false, fill: false, padding: 0)
      vbox.pack_start(@terminal_panel.widget,   expand: false, fill: false, padding: 0)
      vbox.pack_start(@status_bar,              expand: false, fill: false, padding: 0)
      add(vbox)
    end

    def apply_css
      base     = ENV["ITAPI_ROOT"] || File.expand_path("../../..", __dir__)
      css_path = File.join(base, "assets", "style.css")
      return unless File.exist?(css_path)

      provider = Gtk::CssProvider.new
      provider.load(path: css_path)
      Gtk::StyleContext.add_provider_for_screen(
        Gdk::Screen.default,
        provider,
        Gtk::StyleProvider::PRIORITY_APPLICATION
      )
    end
  end
  # rubocop:enable Metrics/ClassLength
end
