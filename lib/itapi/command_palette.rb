# frozen_string_literal: true

module Itapi
  # Ctrl+Shift+P command palette — lists all available editor commands.
  class CommandPalette
    def initialize(window, tab_manager, find_bar)
      @window      = window
      @tab_manager = tab_manager
      @find_bar    = find_bar
      @dialog      = nil
    end

    def show
      @dialog&.destroy
      build_dialog
      @dialog.present
    end

    private

    # Commands are evaluated lazily (lambdas) so they always use current state.
    # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    def commands
      tm = @tab_manager
      fb = @find_bar
      w  = @window
      [
        { label: "File: New Tab",              keys: "Ctrl+T",         action: -> { tm.new_tab } },
        { label: "File: Open…",                keys: "Ctrl+O",         action: -> { tm.current_file_manager&.open_file } },
        { label: "File: Save",                 keys: "Ctrl+S",         action: -> { tm.current_file_manager&.save_file } },
        { label: "File: Save As…",             keys: "Ctrl+Shift+S",   action: -> { tm.current_file_manager&.save_as } },
        { label: "File: Close Tab",            keys: "Ctrl+W",         action: -> { tm.close_tab(tm.current_entry) } },
        { label: "Find: Show Find Bar",        keys: "Ctrl+F",         action: -> { fb.show_for(tm.current_editor) } },
        { label: "Find: Next Match",           keys: "Enter",          action: -> { fb.show_for(tm.current_editor) } },
        { label: "Tab: Next",                  keys: "Ctrl+Tab",       action: -> { tm.next_tab } },
        { label: "Tab: Previous",              keys: "Ctrl+Shift+Tab", action: -> { tm.prev_tab } },
        { label: "Edit: Undo",                 keys: "Ctrl+Z",         action: lambda {
          buf = tm.current_editor&.buffer
          buf&.undo if buf&.can_undo?
        } },
        { label: "Edit: Redo", keys: "Ctrl+Shift+Z", action: lambda {
          buf = tm.current_editor&.buffer
          buf&.redo if buf&.can_redo?
        } },
        { label: "Edit: Select All",           keys: "Ctrl+A",         action: -> { tm.current_editor&.view&.emit("select-all", true) } },
        { label: "View: File Finder",          keys: "Ctrl+P",         action: -> { w.show_file_finder } },
        { label: "View: Command Palette",      keys: "Ctrl+Shift+P",   action: -> { w.show_command_palette } },
        { label: "View: Toggle Sidebar",       keys: "Ctrl+B",         action: -> { w.toggle_sidebar } },
        { label: "View: Zoom In",              keys: "Ctrl++",         action: -> { w.zoom_in } },
        { label: "View: Zoom Out",             keys: "Ctrl+-",         action: -> { w.zoom_out } },
        { label: "View: Reset Zoom",           keys: "Ctrl+0",         action: -> { w.zoom_reset } },
        { label: "View: Toggle Word Wrap",     keys: "Alt+Z",          action: -> { w.toggle_wrap } },
        { label: "View: Select Language",      keys: "",               action: -> { w.show_lang_selector } },
        { label: "File: New Window",           keys: "Ctrl+Shift+N",   action: -> { w.new_window } },
        { label: "View: Toggle Terminal",      keys: "Ctrl+`",         action: -> { w.toggle_terminal if w.respond_to?(:toggle_terminal) } },
        { label: "Search: Find in Project",    keys: "Ctrl+Shift+F",   action: -> { w.show_project_search if w.respond_to?(:show_project_search) } },
        { label: "LSP: Trigger Completion",    keys: "Ctrl+Space",     action: -> { w.trigger_completion if w.respond_to?(:trigger_completion) } },
        { label: "LSP: Go to Definition",      keys: "F12",            action: -> { w.lsp_go_to_definition if w.respond_to?(:lsp_go_to_definition) } },
        { label: "LSP: Find References",       keys: "Shift+F12",      action: -> { w.lsp_find_references if w.respond_to?(:lsp_find_references) } },
        { label: "LSP: Show Hover Docs",       keys: "",               action: -> { w.lsp_hover if w.respond_to?(:lsp_hover) } },
        { label: "Application: Quit",          keys: "Ctrl+Q",         action: -> { w.close_app } }
      ]
    end
    # rubocop:enable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    def build_dialog
      @dialog = Gtk::Window.new(:toplevel)
      @dialog.title = "Command Palette"
      @dialog.set_default_size(540, 360)
      @dialog.transient_for = @window
      @dialog.modal = true
      @dialog.skip_taskbar_hint = true
      @dialog.skip_pager_hint = true
      @dialog.style_context.add_class("palette-window")

      vbox = Gtk::Box.new(:vertical, 0)

      # Search entry
      entry = Gtk::SearchEntry.new
      entry.placeholder_text = "Type a command…"
      entry.style_context.add_class("palette-entry")
      entry.margin_top    = 8
      entry.margin_bottom = 4
      entry.margin_start  = 8
      entry.margin_end    = 8

      # Scrollable list
      scroll = Gtk::ScrolledWindow.new
      scroll.set_policy(:never, :automatic)
      scroll.expand = true

      list = Gtk::ListBox.new
      list.style_context.add_class("palette-list")
      list.activate_on_single_click = false

      all_commands = commands
      all_commands.each do |cmd|
        row = build_row(cmd[:label], cmd[:keys])
        row.instance_variable_set(:@cmd, cmd)
        list.add(row)
      end
      list.show_all
      scroll.add(list)

      # Filter as user types
      entry.signal_connect("changed") do
        query = entry.text.downcase.strip
        list.set_filter_func do |row|
          query.empty? || fuzzy_match?(query, row.instance_variable_get(:@cmd)[:label])
        end
        list.invalidate_filter
        # Select first visible row
        list.select_row(first_visible(list))
      end

      # Keyboard navigation: arrow keys move list selection while focus is in entry
      entry.signal_connect("key-press-event") do |_, event|
        case Gdk::Keyval.to_lower(event.keyval)
        when Gdk::Keyval::KEY_Down
          move_selection(list, :down)
          true
        when Gdk::Keyval::KEY_Up
          move_selection(list, :up)
          true
        when Gdk::Keyval::KEY_Return, Gdk::Keyval::KEY_KP_Enter
          activate_selected(list)
          true
        when Gdk::Keyval::KEY_Escape
          @dialog.destroy
          true
        end
      end

      # Click or Enter on row executes command
      list.signal_connect("row-activated") do |_, row|
        cmd = row.instance_variable_get(:@cmd)
        @dialog.destroy
        cmd[:action].call
      end

      @dialog.signal_connect("key-press-event") do |_, event|
        @dialog.destroy if event.keyval == Gdk::Keyval::KEY_Escape
      end

      vbox.pack_start(entry, expand: false, fill: false, padding: 0)
      vbox.pack_start(scroll, expand: true, fill: true, padding: 0)

      @dialog.add(vbox)
      @dialog.show_all

      # Select first row and focus entry
      list.select_row(list.get_row_at_index(0))
      entry.grab_focus
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize

    def build_row(label_text, keys_text)
      row = Gtk::ListBoxRow.new
      row.style_context.add_class("palette-row")

      box = Gtk::Box.new(:horizontal, 8)
      box.margin_top    = 4
      box.margin_bottom = 4
      box.margin_start  = 12
      box.margin_end    = 12

      lbl = Gtk::Label.new(label_text)
      lbl.xalign = 0.0
      lbl.expand = true

      keys_lbl = Gtk::Label.new(keys_text)
      keys_lbl.xalign = 1.0
      keys_lbl.style_context.add_class("palette-keys")

      box.pack_start(lbl,      expand: true,  fill: true,  padding: 0)
      box.pack_start(keys_lbl, expand: false, fill: false, padding: 0)
      row.add(box)
      row
    end

    def fuzzy_match?(query, text)
      t = text.downcase
      qi = 0
      t.each_char do |c|
        qi += 1 if c == query[qi]
        return true if qi >= query.length
      end
      false
    end

    def first_visible(list)
      list.children.find(&:visible?)
    end

    def move_selection(list, dir)
      rows    = list.children.select(&:visible?)
      current = list.selected_row
      idx     = current ? rows.index(current) : -1
      next_idx = dir == :down ? [idx + 1, rows.length - 1].min : [idx - 1, 0].max
      list.select_row(rows[next_idx])
      rows[next_idx]&.grab_focus
    end

    def activate_selected(list)
      row = list.selected_row || first_visible(list)
      return unless row

      cmd = row.instance_variable_get(:@cmd)
      @dialog.destroy
      cmd[:action].call
    end
  end
end
