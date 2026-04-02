# frozen_string_literal: true

module Itapi
  # Dialog for selecting the syntax-highlighting language of the current buffer.
  class LangSelector
    def initialize(window, tab_manager)
      @window      = window
      @tab_manager = tab_manager
    end

    # rubocop:disable Metrics/MethodLength, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    def show
      editor = @tab_manager.current_editor
      return unless editor

      dialog = Gtk::Dialog.new(
        title: "Select Language",
        parent: @window,
        flags: :destroy_with_parent
      )
      dialog.set_default_size(300, 450)
      dialog.style_context.add_class("palette-window")

      content = dialog.content_area

      search = Gtk::SearchEntry.new
      search.style_context.add_class("palette-entry")
      search.placeholder_text = "Filter languages…"
      search.margin = 6

      manager   = GtkSource::LanguageManager.default
      all_langs = (manager.language_ids || [])
                  .map { |id| manager.get_language(id) }
                  .compact
                  .sort_by(&:name)

      list = Gtk::ListBox.new
      list.style_context.add_class("palette-list")
      list.selection_mode = :single
      list.activate_on_single_click = true

      # Apply language and close dialog
      apply = lambda do |name|
        if name == "Plain Text"
          editor.buffer.language = nil
          editor.instance_variable_set(:@current_language, "Plain Text")
        else
          lang = all_langs.find { |l| l.name == name }
          if lang
            editor.buffer.language = lang
            editor.instance_variable_set(:@current_language, lang.name)
          end
        end
        @window.update_status_bar
        dialog.destroy
      end

      # "Plain Text" option first
      plain_lbl = make_label("Plain Text")
      list.insert(plain_lbl, -1)

      all_langs.each { |lang| list.insert(make_label(lang.name), -1) }

      # Filter as user types
      filter_text = ""
      search.signal_connect("search-changed") do
        filter_text = search.text.downcase
        list.invalidate_filter
      end

      list.set_filter_func do |row|
        lbl = row.child
        next true unless lbl.respond_to?(:text)

        filter_text.empty? || lbl.text.downcase.include?(filter_text)
      end

      list.signal_connect("row-activated") do |_, row|
        name = row.child&.text
        apply.call(name) if name
      end

      # Keyboard navigation while focus is in search entry
      search.signal_connect("key-press-event") do |_, event|
        case Gdk::Keyval.to_lower(event.keyval)
        when Gdk::Keyval::KEY_Down
          move_selection(list, :down)
          true
        when Gdk::Keyval::KEY_Up
          move_selection(list, :up)
          true
        when Gdk::Keyval::KEY_Return, Gdk::Keyval::KEY_KP_Enter
          row = list.selected_row || list.children.find(&:visible?)
          apply.call(row&.child&.text) if row
          true
        when Gdk::Keyval::KEY_Escape
          dialog.destroy
          true
        end
      end

      dialog.signal_connect("key-press-event") do |_, event|
        dialog.destroy if event.keyval == Gdk::Keyval::KEY_Escape
      end

      sw = Gtk::ScrolledWindow.new
      sw.set_policy(:never, :automatic)
      sw.expand = true
      sw.add(list)

      content.pack_start(search, expand: false, fill: false, padding: 0)
      content.pack_start(sw,     expand: true,  fill: true,  padding: 0)
      content.show_all

      list.select_row(list.get_row_at_index(0))
      search.grab_focus
      dialog.show
    end
    # rubocop:enable Metrics/MethodLength, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

    private

    def make_label(text)
      lbl = Gtk::Label.new(text)
      lbl.xalign       = 0.0
      lbl.margin_start = 12
      lbl.margin_end   = 12
      lbl.margin_top   = 3
      lbl.margin_bottom = 3
      lbl
    end

    def move_selection(list, dir)
      rows    = list.children.select(&:visible?)
      current = list.selected_row
      idx     = current ? rows.index(current) : -1
      next_idx = dir == :down ? [idx + 1, rows.length - 1].min : [idx - 1, 0].max
      list.select_row(rows[next_idx])
    end
  end
end
