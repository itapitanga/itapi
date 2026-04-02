# frozen_string_literal: true

module Itapi
  class Editor
    attr_reader :view, :buffer, :current_language

    FONT        = "Monospace 13"
    INDENT_SIZE = 2

    # Preferred source-view color schemes, tried in order
    COLOR_SCHEMES = %w[Adwaita-dark classic-dark cobalt oblivion].freeze

    def initialize
      @buffer = GtkSource::Buffer.new
      @view   = GtkSource::View.new
      @view.buffer = @buffer
      @current_language = nil

      configure_view
      configure_buffer
      apply_color_scheme
    end

    # Detect and apply syntax highlighting based on filename/content
    def set_language_for_file(path)
      manager = GtkSource::LanguageManager.default
      lang    = manager.guess_language(path, nil)
      @buffer.language  = lang
      @current_language = lang&.name || "Plain Text"
    end

    # Wrap the view in a scrolled window ready to be packed into a container
    def scrolled_widget
      @scrolled ||= begin
        sw = Gtk::ScrolledWindow.new
        sw.set_policy(:automatic, :automatic)
        sw.add(@view)
        sw
      end
    end

    private

    def configure_view
      @view.show_line_numbers     = true
      @view.highlight_current_line = true
      @view.auto_indent           = true
      @view.insert_spaces_instead_of_tabs = true
      @view.tab_width             = INDENT_SIZE
      @view.indent_width          = INDENT_SIZE
      # Smooth pixel-by-pixel scrolling (GTK3 default is line-based)
      @view.pixels_above_lines    = 0
      @view.pixels_below_lines    = 0

      # Monospace font
      font_desc = Pango::FontDescription.new(FONT)
      @view.override_font(font_desc)
    end

    def configure_buffer
      # Enable undo/redo history
      @buffer.highlight_syntax    = true
      @buffer.highlight_matching_brackets = true
    end

    def apply_color_scheme
      manager = GtkSource::StyleSchemeManager.default
      scheme  = COLOR_SCHEMES.lazy.filter_map { |name| manager.get_scheme(name) }.first
      @buffer.style_scheme = scheme if scheme
    end
  end
end
