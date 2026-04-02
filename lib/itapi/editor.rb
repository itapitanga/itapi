# frozen_string_literal: true

module Itapi
  # Wraps a GtkSourceView + GtkSourceBuffer pair with font, theme, and indent helpers.
  class Editor
    FONT_NAME         = "Monospace"
    FONT_SIZE_DEFAULT = 13
    FONT_SIZE_MIN     = 7
    FONT_SIZE_MAX     = 32
    INDENT_SIZE       = 2

    # Preferred source-view color schemes, tried in order
    COLOR_SCHEMES = %w[Adwaita-dark classic-dark cobalt oblivion].freeze

    attr_reader :view, :buffer, :current_language, :font_size

    def initialize
      @buffer       = GtkSource::Buffer.new
      @view         = GtkSource::View.new
      @view.buffer  = @buffer
      @current_language = nil
      @font_size    = FONT_SIZE_DEFAULT
      @wrap_enabled = false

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
      @scrolled_widget ||= begin
        sw = Gtk::ScrolledWindow.new
        sw.set_policy(:automatic, :automatic)
        sw.add(@view)
        sw
      end
    end

    # ── Font zoom ────────────────────────────────────────────────────────────

    def set_font_size(size)
      @font_size = size.clamp(FONT_SIZE_MIN, FONT_SIZE_MAX)
      @view.override_font(Pango::FontDescription.new("#{FONT_NAME} #{@font_size}"))
    end

    def zoom_in  = set_font_size(@font_size + 1)
    def zoom_out = set_font_size(@font_size - 1)
    def zoom_reset = set_font_size(FONT_SIZE_DEFAULT)

    # ── Word wrap ────────────────────────────────────────────────────────────

    def wrap_enabled? = @wrap_enabled

    def toggle_wrap
      @wrap_enabled = !@wrap_enabled
      @view.wrap_mode = @wrap_enabled ? :word_char : :none
    end

    private

    def configure_view
      @view.show_line_numbers = true
      @view.highlight_current_line        = true
      @view.auto_indent                   = true
      @view.insert_spaces_instead_of_tabs = true
      @view.tab_width                     = INDENT_SIZE
      @view.indent_width                  = INDENT_SIZE
      @view.pixels_above_lines            = 0
      @view.pixels_below_lines            = 0
      @view.wrap_mode                     = :none
      @view.override_font(Pango::FontDescription.new("#{FONT_NAME} #{FONT_SIZE_DEFAULT}"))
    end

    def configure_buffer
      @buffer.highlight_syntax             = true
      @buffer.highlight_matching_brackets  = true
    end

    def apply_color_scheme
      manager = GtkSource::StyleSchemeManager.default
      scheme  = COLOR_SCHEMES.lazy.filter_map { |name| manager.get_scheme(name) }.first
      @buffer.style_scheme = scheme if scheme
    end
  end
end
