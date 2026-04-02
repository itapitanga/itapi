# frozen_string_literal: true

require_relative "tab_manager"
require_relative "find_bar"
require_relative "command_palette"
require_relative "file_finder"
require_relative "keybindings"

module Itapi
  class Window < Gtk::ApplicationWindow
    APP_NAME = "itapi"

    attr_reader :tab_manager, :find_bar

    def initialize(app)
      super(app)
      set_default_size(1200, 800)
      set_position(:center)

      @tab_manager      = TabManager.new(self)
      @find_bar         = FindBar.new
      @command_palette  = CommandPalette.new(self, @tab_manager, @find_bar)
      @file_finder      = FileFinder.new(self, @tab_manager)

      build_header_bar
      build_status_bar
      build_layout
      apply_css

      # Wire tab-switch callback
      @tab_manager.on_switch = method(:on_tab_switched)

      Keybindings.setup(self, @tab_manager, @find_bar, @command_palette, @file_finder)

      # Open the initial blank tab
      @tab_manager.new_tab

      update_title
      update_status_bar
    end

    # ── Public interface called by FileManager, TabManager ────────────────────

    def update_title
      fm   = @tab_manager.current_file_manager
      name = fm&.current_path ? File.basename(fm.current_path) : "untitled"
      dot  = fm&.modified? ? " ●" : ""
      self.title = "#{APP_NAME} — #{name}#{dot}"
      @header_label&.text = name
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
      pct   = total > 0 ? ((iter.line * 100.0) / total).round : 0

      @status_label&.text = "  Ln #{line}, Col #{col}    #{lang}    UTF-8    #{pct}%  "
    end

    def show_command_palette
      @command_palette.show
    end

    def show_file_finder
      @file_finder.show
    end

    def open_file(path)
      @tab_manager.open_in_current_or_new(path)
    end

    def close_app
      return destroy unless @tab_manager.any_modified?
      destroy if @tab_manager.close_all_for_quit
    end

    private

    def on_tab_switched(entry)
      update_title
      update_status_bar
      @find_bar.set_editor(entry&.editor)
      connect_cursor_signal(entry&.editor)
    end

    def connect_cursor_signal(editor)
      return unless editor
      editor.buffer.signal_connect("notify::cursor-position") { update_status_bar }
    end

    def build_header_bar
      @header_bar = Gtk::HeaderBar.new
      @header_bar.show_close_button = true

      @header_label = Gtk::Label.new("untitled")
      @header_label.style_context.add_class("header-filename")
      @header_bar.custom_title = @header_label

      # Left: Open
      open_btn = Gtk::Button.new(label: "Open")
      open_btn.style_context.add_class("suggested-action")
      open_btn.tooltip_text = "Open file (Ctrl+O)"
      open_btn.signal_connect("clicked") { @tab_manager.current_file_manager&.open_file }
      @header_bar.pack_start(open_btn)

      # Right: Save, New Tab
      save_btn = Gtk::Button.new(label: "Save")
      save_btn.tooltip_text = "Save (Ctrl+S)"
      save_btn.signal_connect("clicked") { @tab_manager.current_file_manager&.save_file }

      new_btn = Gtk::Button.new(label: "New Tab")
      new_btn.tooltip_text = "New tab (Ctrl+T)"
      new_btn.signal_connect("clicked") { @tab_manager.new_tab }

      # Command palette button (⌘)
      palette_btn = Gtk::Button.new(label: "⌘")
      palette_btn.tooltip_text = "Command palette (Ctrl+Shift+P)"
      palette_btn.signal_connect("clicked") { @command_palette.show }

      @header_bar.pack_end(palette_btn)
      @header_bar.pack_end(save_btn)
      @header_bar.pack_end(new_btn)

      self.titlebar = @header_bar
    end

    def build_status_bar
      @status_bar = Gtk::Box.new(:horizontal, 0)
      @status_bar.style_context.add_class("status-bar")

      @status_label = Gtk::Label.new("  Ln 1, Col 1    Plain Text    UTF-8    0%  ")
      @status_label.xalign = 0.0
      @status_label.style_context.add_class("status-label")

      @status_bar.pack_start(@status_label, expand: false, fill: false, padding: 0)

      # cursor-position signal is connected per-editor when tabs are created/switched
      # See connect_cursor_signal called from on_tab_switched
    end

    def build_layout
      vbox = Gtk::Box.new(:vertical, 0)
      vbox.pack_start(@tab_manager.notebook, expand: true,  fill: true,  padding: 0)
      vbox.pack_start(@find_bar.widget,      expand: false, fill: false, padding: 0)
      vbox.pack_start(@status_bar,           expand: false, fill: false, padding: 0)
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
end
