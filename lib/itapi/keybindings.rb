# frozen_string_literal: true

module Itapi
  # Maps keyboard events to editor actions. All logic is in class-level methods.
  module Keybindings
    # rubocop:disable Metrics/ParameterLists
    def self.setup(window, tab_manager, find_bar, command_palette, file_finder,
                   terminal_panel = nil, project_search = nil)
      window.signal_connect("key-press-event") do |_widget, event|
        handle(event, window, tab_manager, find_bar, command_palette,
               file_finder, terminal_panel, project_search)
      end
    end

    # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/PerceivedComplexity
    def self.handle(event, window, tab_manager, find_bar, command_palette,
                    file_finder, terminal_panel = nil, project_search = nil)
      ctrl  = event.state.control_mask?
      shift = event.state.shift_mask?
      alt   = event.state.mod1_mask?
      key   = Gdk::Keyval.to_lower(event.keyval)

      if ctrl && shift
        case key
        when Gdk::Keyval::KEY_s
          tab_manager.current_file_manager&.save_as
          true
        when Gdk::Keyval::KEY_z
          redo_action(tab_manager)
          true
        when Gdk::Keyval::KEY_p
          command_palette.show
          true
        when Gdk::Keyval::KEY_Tab
          tab_manager.prev_tab
          true
        when Gdk::Keyval::KEY_n
          window.new_window
          true
        when Gdk::Keyval::KEY_f
          project_search&.show
          true
        end

      elsif ctrl
        case key
        when Gdk::Keyval::KEY_s
          tab_manager.current_file_manager&.save_file
          true
        when Gdk::Keyval::KEY_o
          tab_manager.current_file_manager&.open_file
          true
        when Gdk::Keyval::KEY_n, Gdk::Keyval::KEY_t
          tab_manager.new_tab
          true
        when Gdk::Keyval::KEY_w
          tab_manager.close_tab(tab_manager.current_entry)
          true
        when Gdk::Keyval::KEY_y
          redo_action(tab_manager)
          true
        when Gdk::Keyval::KEY_f
          if find_bar.visible?
            find_bar.hide
          else
            find_bar.show_for(tab_manager.current_editor)
          end
          true
        when Gdk::Keyval::KEY_p
          file_finder.show
          true
        when Gdk::Keyval::KEY_Tab
          tab_manager.next_tab
          true
        when Gdk::Keyval::KEY_q
          window.close_app
          true
        when Gdk::Keyval::KEY_b
          window.toggle_sidebar
          true
        when Gdk::Keyval::KEY_equal, Gdk::Keyval::KEY_plus
          window.zoom_in
          true
        when Gdk::Keyval::KEY_minus
          window.zoom_out
          true
        when Gdk::Keyval::KEY_0
          window.zoom_reset
          true
        when Gdk::Keyval::KEY_grave
          # Ctrl+` — toggle terminal
          terminal_panel&.toggle
          true
        when Gdk::Keyval::KEY_space
          window.trigger_completion if window.respond_to?(:trigger_completion)
          true
        end

      elsif shift
        case event.keyval
        when Gdk::Keyval::KEY_F12
          window.lsp_find_references if window.respond_to?(:lsp_find_references)
          true
        end

      elsif alt
        case key
        when Gdk::Keyval::KEY_z
          window.toggle_wrap
          true
        when Gdk::Keyval::KEY_F4
          window.close_app
          true
        end

      else
        case event.keyval
        when Gdk::Keyval::KEY_F12
          window.lsp_go_to_definition if window.respond_to?(:lsp_go_to_definition)
          true
        end
      end
    end

    def self.redo_action(tab_manager)
      buf = tab_manager.current_editor&.buffer
      buf&.redo if buf&.can_redo?
    end

    # rubocop:enable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/PerceivedComplexity
    # rubocop:enable Metrics/ParameterLists
    private_class_method :handle, :redo_action
  end
end
