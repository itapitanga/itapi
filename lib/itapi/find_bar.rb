# frozen_string_literal: true

module Itapi
  # Inline find/replace bar using GtkSource::SearchContext.
  class FindBar
    attr_reader :widget

    def initialize
      @current_editor  = nil
      @context         = nil
      @settings        = GtkSource::SearchSettings.new
      @settings.wrap_around    = true
      @settings.case_sensitive = false

      build_widget
    end

    # Bind find bar to a new editor (called on tab switch).
    def set_editor(editor)
      @current_editor = editor
      rebuild_context
    end

    # Show the bar, optionally pre-filling search text from current selection.
    def show_for(editor)
      set_editor(editor)
      prefill = selected_text(editor)
      @search_entry.text = prefill if prefill && !prefill.empty?
      @widget.visible = true
      @search_entry.grab_focus
      update_search
    end

    def hide
      @widget.visible = false
      @context&.highlight = false
      @current_editor&.view&.grab_focus
    end

    def visible?
      @widget.visible?
    end

    private

    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    def build_widget
      @widget = Gtk::Box.new(:horizontal, 4)
      @widget.style_context.add_class("find-bar")
      @widget.visible = false

      # Close button
      close_btn = small_button("✕")
      close_btn.signal_connect("clicked") { hide }

      # Search entry
      @search_entry = Gtk::SearchEntry.new
      @search_entry.placeholder_text = "Find…"
      @search_entry.width_chars = 28
      @search_entry.signal_connect("changed")      { update_search }
      @search_entry.signal_connect("activate")     { find_next }
      @search_entry.signal_connect("key-press-event") do |_, event|
        case Gdk::Keyval.to_lower(event.keyval)
        when Gdk::Keyval::KEY_Escape then hide
                                          true
        when Gdk::Keyval::KEY_Return
          if event.state.shift_mask?
            find_prev
            true
          end
        end
      end

      # Prev / Next buttons
      prev_btn = small_button("▲")
      next_btn = small_button("▼")
      prev_btn.tooltip_text = "Previous match (Shift+Enter)"
      next_btn.tooltip_text = "Next match (Enter)"
      prev_btn.signal_connect("clicked") { find_prev }
      next_btn.signal_connect("clicked") { find_next }

      # Match count label
      @count_label = Gtk::Label.new("")
      @count_label.style_context.add_class("find-count")

      # Separator between find and replace
      sep = Gtk::Separator.new(:vertical)

      # Replace entry
      @replace_entry = Gtk::Entry.new
      @replace_entry.placeholder_text = "Replace…"
      @replace_entry.width_chars = 22
      @replace_entry.signal_connect("activate") { replace_next }

      replace_btn     = small_button("Replace")
      replace_all_btn = small_button("All")
      replace_btn.tooltip_text     = "Replace current match"
      replace_all_btn.tooltip_text = "Replace all matches"
      replace_btn.signal_connect("clicked")     { replace_next }
      replace_all_btn.signal_connect("clicked") { replace_all }

      # Case-sensitive toggle
      @case_btn = Gtk::ToggleButton.new
      @case_btn.add(Gtk::Label.new("Aa"))
      @case_btn.tooltip_text = "Case sensitive"
      @case_btn.style_context.add_class("find-toggle")
      @case_btn.signal_connect("toggled") do
        @settings.case_sensitive = @case_btn.active?
        update_search
      end

      [close_btn, @search_entry, prev_btn, next_btn,
       @count_label, @case_btn, sep,
       @replace_entry, replace_btn, replace_all_btn].each do |w|
        @widget.pack_start(w, expand: false, fill: false, padding: 2)
      end

      @widget.show_all
      @widget.visible = false
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize

    def small_button(label_text)
      btn = Gtk::Button.new(label: label_text)
      btn.relief = :none
      btn.focus_on_click = false
      btn
    end

    def rebuild_context
      @context&.highlight = false
      return unless @current_editor

      @context = GtkSource::SearchContext.new(@current_editor.buffer, @settings)
      @context.highlight = @widget.visible?
      update_count_label
    end

    def update_search
      return unless @context

      @settings.search_text = @search_entry.text
      @context.highlight    = @widget.visible? && !@search_entry.text.empty?

      # Move to first match from current cursor position on each keystroke
      find_next(from_cursor: true) unless @search_entry.text.empty?
      update_count_label

      # Visual feedback: red entry if no matches
      if @search_entry.text.empty?
        @search_entry.style_context.remove_class("find-no-match")
      else
        GLib::Idle.add do
          count = begin
            @context&.occurrences_count
          rescue StandardError
            -1
          end
          if count.zero?
            @search_entry.style_context.add_class("find-no-match")
          else
            @search_entry.style_context.remove_class("find-no-match")
          end
          false # run once
        end
      end
    end

    def find_next(from_cursor: false)
      return unless @context && @current_editor

      buf  = @current_editor.buffer
      iter = if from_cursor
               buf.get_iter_at(offset: buf.cursor_position)
             else
               # Start after current selection end
               _, sel_end = selection_bounds(buf)
               sel_end || buf.get_iter_at(offset: buf.cursor_position)
             end

      result = begin
        @context.forward(iter)
      rescue StandardError
        nil
      end
      return unless result.is_a?(Array) && result[0]

      _, m_start, m_end = result
      buf.select_range(m_start, m_end)
      @current_editor.view.scroll_to_iter(m_start, 0.1, false, 0.0, 0.5)
      update_count_label
    end

    def find_prev
      return unless @context && @current_editor

      buf = @current_editor.buffer
      sel_start, = selection_bounds(buf)
      iter = sel_start || buf.get_iter_at(offset: buf.cursor_position)

      result = begin
        @context.backward(iter)
      rescue StandardError
        nil
      end
      return unless result.is_a?(Array) && result[0]

      _, m_start, m_end = result
      buf.select_range(m_start, m_end)
      @current_editor.view.scroll_to_iter(m_start, 0.1, false, 0.0, 0.5)
      update_count_label
    end

    def replace_next
      return unless @context && @current_editor

      buf = @current_editor.buffer
      sel_start, sel_end = selection_bounds(buf)
      if sel_start && sel_end
        begin
          @context.replace(sel_start, sel_end, @replace_entry.text)
        rescue StandardError
          nil
        end
      end
      find_next
    end

    def replace_all
      return unless @context

      count = begin
        @context.replace_all(@replace_entry.text)
      rescue StandardError
        0
      end
      update_count_label
      count
    end

    def update_count_label
      return unless @context

      GLib::Idle.add do
        count = begin
          @context&.occurrences_count
        rescue StandardError
          -1
        end
        @count_label.text = count >= 0 ? "#{count} match#{"es" unless count == 1}" : ""
        false
      end
    end

    def selection_bounds(buf)
      bounds = buf.selection_bounds
      # Ruby-GNOME returns [start_iter, end_iter] when there's a selection
      bounds.length >= 2 ? [bounds[0], bounds[1]] : [nil, nil]
    rescue StandardError
      [nil, nil]
    end

    def selected_text(editor)
      return nil unless editor

      buf = editor.buffer
      s, e = selection_bounds(buf)
      return nil unless s && e

      buf.get_text(s, e, false)
    rescue StandardError
      nil
    end
  end
end
