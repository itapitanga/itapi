# frozen_string_literal: true

module Itapi
  # Handles open, save, and encoding for a single editor tab.
  class FileManager
    attr_reader :current_path

    # on_modified:  called whenever the buffer's modified flag changes (tab label refresh)
    # on_saved:     called with the saved path after a successful save (for git gutter etc.)
    # recent_files: RecentFiles module reference for persisting open/save history
    def initialize(window, editor, on_modified: nil, on_saved: nil, recent_files: nil)
      @window       = window
      @editor       = editor
      @recent_files = recent_files
      @on_saved     = on_saved
      @current_path = nil

      @editor.buffer.signal_connect("modified-changed") do
        on_modified&.call
      end
    end

    def modified?
      @editor.buffer.modified?
    end

    # Open a file. If path is nil or a directory, show a file-chooser dialog.
    def open_file(path = nil)
      if path && File.directory?(path)
        path = file_chooser_open(start_dir: File.expand_path(path))
      elsif path.nil?
        path = file_chooser_open
      end
      return false unless path

      # Read as binary first to detect null bytes (images, compiled files, etc.)
      begin
        raw = File.binread(path)
      rescue StandardError => e
        error_dialog("Cannot open file", e.message)
        return false
      end

      if raw.include?("\x00")
        error_dialog("Cannot open binary file",
                     "\"#{File.basename(path)}\" is a binary file and cannot be opened as text.")
        return false
      end

      content = raw.force_encoding("UTF-8")
      content = content.encode("UTF-8", invalid: :replace, undef: :replace, replace: "?") \
        unless content.valid_encoding?

      @editor.buffer.begin_not_undoable_action
      @editor.buffer.text = content
      @editor.buffer.end_not_undoable_action

      @editor.buffer.modified = false
      @current_path = path
      @editor.set_language_for_file(path)
      @recent_files&.push(path)
      @window.update_title
      @window.update_status_bar
      true
    end

    def save_file
      return save_as if @current_path.nil?

      write_to_disk(@current_path)
    end

    def save_as
      path = file_chooser_save
      return false unless path

      @current_path = path
      @editor.set_language_for_file(path)
      write_to_disk(path)
      @window.update_title
      @window.update_status_bar
      true
    end

    def new_file
      if modified?
        case confirm_save_dialog
        when :save    then return false unless save_file
        when :discard # continue
        when :cancel  then return false
        end
      end

      @editor.buffer.begin_not_undoable_action
      @editor.buffer.text = ""
      @editor.buffer.end_not_undoable_action

      @editor.buffer.modified = false
      @current_path = nil
      @editor.buffer.language = nil
      @editor.instance_variable_set(:@current_language, nil)
      @window.update_title
      @window.update_status_bar
      true
    end

    private

    def write_to_disk(path)
      File.write(path, @editor.buffer.text, encoding: "UTF-8")
      @editor.buffer.modified = false
      @recent_files&.push(path)
      @window.update_title
      @on_saved&.call(path)
      true
    rescue StandardError => e
      error_dialog("Cannot save file", e.message)
      false
    end

    def file_chooser_open(start_dir: nil)
      dialog = Gtk::FileChooserDialog.new(
        title: "Open File",
        parent: @window,
        action: :open,
        buttons: [[Gtk::Stock::CANCEL, :cancel], [Gtk::Stock::OPEN, :accept]]
      )
      dialog.set_current_folder(start_dir) if start_dir
      add_all_files_filter(dialog)
      path = dialog.run == :accept ? dialog.filename : nil
      dialog.destroy
      path
    end

    def file_chooser_save
      dialog = Gtk::FileChooserDialog.new(
        title: "Save File As",
        parent: @window,
        action: :save,
        buttons: [[Gtk::Stock::CANCEL, :cancel], [Gtk::Stock::SAVE, :accept]]
      )
      dialog.do_overwrite_confirmation = true
      dialog.current_name = File.basename(@current_path) if @current_path
      add_all_files_filter(dialog)
      path = dialog.run == :accept ? dialog.filename : nil
      dialog.destroy
      path
    end

    def add_all_files_filter(dialog)
      filter = Gtk::FileFilter.new
      filter.name = "All files"
      filter.add_pattern("*")
      dialog.add_filter(filter)
    end

    def confirm_save_dialog
      name = @current_path ? File.basename(@current_path) : "untitled"
      dialog = Gtk::MessageDialog.new(
        parent: @window,
        flags: :destroy_with_parent,
        type: :warning,
        buttons: :none,
        message: "Save changes to \u201c#{name}\u201d before closing?"
      )
      dialog.secondary_text = "If you don't save, your changes will be lost."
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

    def error_dialog(title, message)
      dialog = Gtk::MessageDialog.new(
        parent: @window, flags: :destroy_with_parent,
        type: :error, buttons: :close, message: title
      )
      dialog.secondary_text = message
      dialog.run
      dialog.destroy
    end
  end
end
