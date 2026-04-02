# frozen_string_literal: true

require_relative "editor"
require_relative "file_manager"
require_relative "recent_files"

module Itapi
  # Struct holding all state for a single editor tab.
  TabEntry = Struct.new(:editor, :file_manager, :name_label, keyword_init: true)

  # Manages the GtkNotebook of editor tabs and their associated state.
  class TabManager
    attr_reader :notebook

    # on_switch: called with the new TabEntry whenever the active tab changes.
    attr_writer :on_switch

    # Applied to every new editor when set (keeps zoom consistent across tabs).
    attr_accessor :default_font_size

    def initialize(window)
      @window           = window
      @entries          = []
      @on_switch        = nil
      @default_font_size = nil

      @notebook = Gtk::Notebook.new
      @notebook.scrollable  = true
      @notebook.show_border = false

      # "+" button at the right end of the tab bar
      plus_btn = Gtk::Button.new(label: "+")
      plus_btn.relief = :none
      plus_btn.focus_on_click = false
      plus_btn.tooltip_text = "New tab (Ctrl+T)"
      plus_btn.signal_connect("clicked") { new_tab }
      plus_btn.show
      @notebook.set_action_widget(plus_btn, :end)

      @notebook.signal_connect("switch-page") do |_, _, page_num|
        @on_switch&.call(@entries[page_num])
      end
    end

    # Open a file path. If the current tab is blank, open there; otherwise new tab.
    def open_in_current_or_new(path)
      entry = current_entry
      if entry && !entry.file_manager.current_path && !entry.file_manager.modified?
        entry.file_manager.open_file(path)
      else
        new_tab(path: path)
      end
    end

    def each_editor(&block)
      @entries.each { |e| block.call(e.editor) }
    end

    def new_tab(path: nil)
      editor = Editor.new
      editor.set_font_size(@default_font_size) if @default_font_size
      entry = TabEntry.new(editor: editor, file_manager: nil, name_label: nil)

      # The lambda captures `entry` — safe because modified-changed fires only
      # after the user types, by which time entry.file_manager is already set.
      on_modified = lambda do
        update_entry_label(entry)
        @window.update_title if entry == current_entry
      end

      on_saved = lambda do |path|
        @window.on_file_saved(editor, path) if @window.respond_to?(:on_file_saved)
      end

      fm = FileManager.new(
        @window, editor,
        on_modified: on_modified,
        on_saved: on_saved,
        recent_files: RecentFiles
      )
      entry.file_manager = fm

      name_label, tab_widget = build_tab_widget(entry)
      entry.name_label = name_label

      @entries << entry
      @notebook.append_page(editor.scrolled_widget, tab_widget)
      @notebook.set_tab_reorderable(editor.scrolled_widget, true)

      editor.scrolled_widget.show_all
      @notebook.current_page = @entries.length - 1

      fm.open_file(path) if path
      update_entry_label(entry)

      # Notify window so it connects cursor-position signal for this editor
      @on_switch&.call(entry)

      entry
    end

    def close_tab(entry_or_index)
      entry = entry_or_index.is_a?(Integer) ? @entries[entry_or_index] : entry_or_index
      return unless entry

      if entry.file_manager&.modified?
        result = confirm_close_dialog(entry)
        case result
        when :save    then return unless entry.file_manager.save_file
        when :discard # continue
        when :cancel  then return
        end
      end

      idx = @entries.index(entry)
      return unless idx

      @notebook.remove_page(idx)
      @entries.delete_at(idx)

      new_tab if @entries.empty?
    end

    def close_all_for_quit
      modified = @entries.select { |e| e.file_manager&.modified? }
      return true if modified.empty?

      if modified.size == 1
        result = confirm_close_dialog(modified.first)
        case result
        when :save    then modified.first.file_manager.save_file
        when :discard then true
        when :cancel  then false
        end
      else
        result = confirm_close_all_dialog(modified.size)
        case result
        when :save_all
          modified.each { |e| return false unless e.file_manager.save_file }
          true
        when :discard then true
        when :cancel  then false
        end
      end
    end

    def current_entry
      idx = @notebook.current_page
      idx >= 0 ? @entries[idx] : nil
    end

    def current_editor
      current_entry&.editor
    end

    def current_file_manager
      current_entry&.file_manager
    end

    def any_modified?
      @entries.any? { |e| e.file_manager&.modified? }
    end

    def update_current_label
      update_entry_label(current_entry) if current_entry
    end

    def next_tab
      @notebook.next_page
    end

    def prev_tab
      @notebook.prev_page
    end

    private

    def build_tab_widget(entry)
      box = Gtk::Box.new(:horizontal, 2)
      box.style_context.add_class("tab-box")

      name_label = Gtk::Label.new("untitled")
      name_label.ellipsize = :end
      name_label.max_width_chars = 20

      close_btn = Gtk::Button.new
      close_btn.relief = :none
      close_btn.focus_on_click = false
      close_btn.style_context.add_class("tab-close-btn")
      close_btn.add(Gtk::Label.new("×"))
      close_btn.signal_connect("clicked") { close_tab(entry) }

      box.pack_start(name_label, expand: false, fill: false, padding: 4)
      box.pack_start(close_btn,  expand: false, fill: false, padding: 0)
      box.show_all

      [name_label, box]
    end

    def update_entry_label(entry)
      return unless entry&.name_label

      fm   = entry.file_manager
      name = fm&.current_path ? File.basename(fm.current_path) : "untitled"
      dot  = fm&.modified? ? " ●" : ""
      entry.name_label.text = "#{name}#{dot}"
    end

    def confirm_close_dialog(entry)
      name = entry.file_manager&.current_path ? File.basename(entry.file_manager.current_path) : "untitled"
      dialog = Gtk::MessageDialog.new(
        parent: @window, flags: :destroy_with_parent,
        type: :warning, buttons: :none,
        message: "Save changes to \u201c#{name}\u201d?"
      )
      dialog.secondary_text = "Your changes will be lost if you don't save."
      dialog.add_button("_Discard", :reject)
      dialog.add_button(Gtk::Stock::CANCEL, :cancel)
      dialog.add_button(Gtk::Stock::SAVE,   :accept)
      dialog.default_response = :accept
      result = case dialog.run
               when :accept then :save
               when :reject then :discard
               else              :cancel
               end
      dialog.destroy
      result
    end

    def confirm_close_all_dialog(count)
      dialog = Gtk::MessageDialog.new(
        parent: @window, flags: :destroy_with_parent,
        type: :warning, buttons: :none,
        message: "Save #{count} modified files before closing?"
      )
      dialog.secondary_text = "Your changes will be lost if you don't save."
      dialog.add_button("Discard All", :reject)
      dialog.add_button(Gtk::Stock::CANCEL, :cancel)
      dialog.add_button("Save All", :accept)
      dialog.default_response = :accept
      result = case dialog.run
               when :accept then :save_all
               when :reject then :discard
               else              :cancel
               end
      dialog.destroy
      result
    end
  end
end
