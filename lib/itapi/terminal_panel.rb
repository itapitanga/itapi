# frozen_string_literal: true

module Itapi
  # Integrated terminal panel using Vte::Terminal.
  # Falls back to a simple label if the vte3 gem is not available.
  #
  # Usage:
  #   panel = TerminalPanel.new
  #   vbox.pack_start(panel.widget, expand: false, fill: false, padding: 0)
  #   panel.toggle
  class TerminalPanel
    DEFAULT_HEIGHT = 220
    PANEL_CSS_CLASS = "terminal-panel"

    attr_reader :widget

    def initialize
      @available = load_vte
      build_widget
    end

    def toggle
      if @widget.visible?
        @widget.hide
      else
        @widget.show_all
        @terminal&.grab_focus
      end
    end

    def visible?
      @widget.visible?
    end

    private

    def load_vte
      require "vte3"
      defined?(Vte::Terminal) ? true : false
    rescue LoadError
      false
    end

    def build_widget
      @container = Gtk::Box.new(:vertical, 0)
      @container.style_context.add_class(PANEL_CSS_CLASS)
      @container.set_size_request(-1, DEFAULT_HEIGHT)

      # Separator line at top
      sep = Gtk::Separator.new(:horizontal)
      @container.pack_start(sep, expand: false, fill: false, padding: 0)

      if @available
        build_vte_terminal
      else
        build_fallback_label
      end

      @widget = @container
      @widget.hide # Hidden by default
    end

    def build_vte_terminal
      @terminal = Vte::Terminal.new

      # Configure terminal appearance
      @terminal.set_size_request(-1, DEFAULT_HEIGHT - 4)

      # Set dark background colors
      begin
        bg = Gdk::RGBA.new
        bg.parse("#1e1e1e")
        fg = Gdk::RGBA.new
        fg.parse("#d4d4d4")
        @terminal.set_colors(fg, bg, [])
      rescue StandardError
        # Color setup is cosmetic — ignore failures
      end

      # Spawn default shell
      spawn_shell

      # Scrolled window for the terminal
      sw = Gtk::ScrolledWindow.new
      sw.set_policy(:automatic, :automatic)
      sw.add(@terminal)
      sw.expand = true

      @container.pack_start(sw, expand: true, fill: true, padding: 0)
    rescue StandardError
      # Fall back gracefully if Vte initialization fails
      build_fallback_label
    end

    def spawn_shell
      shell = find_shell
      return unless shell

      begin
        # Ruby vte3 binding signature (GI-derived):
        #   spawn_async(pty_flags, working_dir, argv, spawn_flags, timeout)
        # spawn_flags: 0 = G_SPAWN_DEFAULT, timeout: -1 = no timeout
        if @terminal.respond_to?(:spawn_async)
          @terminal.spawn_async(:default, nil, [shell], 0, -1)
        elsif @terminal.respond_to?(:spawn_sync)
          @terminal.spawn_sync(:default, nil, [shell], nil, :default)
        end
      rescue StandardError => e
        # If spawn fails, terminal will just be empty — acceptable
        warn "itapi: terminal spawn failed: #{e.message}"
      end
    end

    def find_shell
      # Prefer SHELL env var, fall back to common shells
      shell = ENV.fetch("SHELL", nil)
      return shell if shell && File.executable?(shell)

      %w[/bin/bash /bin/sh /usr/bin/bash /usr/bin/sh].find { |s| File.executable?(s) }
    end

    def build_fallback_label
      @terminal = nil
      label = Gtk::Label.new(
        "Terminal not available.\nInstall the 'vte3' gem to enable the integrated terminal:\n  gem install vte3"
      )
      label.justify = :center
      label.style_context.add_class("terminal-fallback-label")
      @container.pack_start(label, expand: true, fill: true, padding: 12)
    end
  end
end
