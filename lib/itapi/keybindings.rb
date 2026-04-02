# frozen_string_literal: true

module Itapi
  module Keybindings
    def self.setup(window, tab_manager, find_bar, command_palette, file_finder)
      window.signal_connect("key-press-event") do |_widget, event|
        handle(event, window, tab_manager, find_bar, command_palette, file_finder)
      end
    end

    def self.handle(event, window, tab_manager, find_bar, command_palette, file_finder)
      ctrl  = event.state.control_mask?
      shift = event.state.shift_mask?
      alt   = event.state.mod1_mask?
      key   = Gdk::Keyval.to_lower(event.keyval)

      if ctrl && shift
        case key
        when Gdk::Keyval::KEY_s
          tab_manager.current_file_manager&.save_as; true
        when Gdk::Keyval::KEY_z
          redo_action(tab_manager); true
        when Gdk::Keyval::KEY_p
          command_palette.show; true
        when Gdk::Keyval::KEY_Tab
          tab_manager.prev_tab; true
        end

      elsif ctrl
        case key
        when Gdk::Keyval::KEY_s
          tab_manager.current_file_manager&.save_file; true
        when Gdk::Keyval::KEY_o
          tab_manager.current_file_manager&.open_file; true
        when Gdk::Keyval::KEY_n, Gdk::Keyval::KEY_t
          tab_manager.new_tab; true
        when Gdk::Keyval::KEY_w
          tab_manager.close_tab(tab_manager.current_entry); true
        when Gdk::Keyval::KEY_y
          redo_action(tab_manager); true
        when Gdk::Keyval::KEY_f
          if find_bar.visible?
            find_bar.hide
          else
            find_bar.show_for(tab_manager.current_editor)
          end
          true
        when Gdk::Keyval::KEY_p
          file_finder.show; true
        when Gdk::Keyval::KEY_Tab
          tab_manager.next_tab; true
        when Gdk::Keyval::KEY_q
          window.close_app; true
        end

      elsif alt
        window.close_app; true if event.keyval == Gdk::Keyval::KEY_F4
      end
    end

    def self.redo_action(tab_manager)
      buf = tab_manager.current_editor&.buffer
      buf&.redo if buf&.can_redo?
    end

    private_class_method :handle, :redo_action
  end
end
