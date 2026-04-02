# frozen_string_literal: true

require "gtk3"
require "gtksourceview3"

require_relative "version"
require_relative "window"

module Itapi
  module App
    def self.run(file_path = nil)
      # Enable GTK dark theme globally before any widget is created
      Gtk::Settings.default.gtk_application_prefer_dark_theme = true

      app = Gtk::Application.new("io.github.itapitanga.itapi", :flags_none)

      app.signal_connect("activate") do
        window = Itapi::Window.new(app)
        window.open_file(file_path) if file_path
        window.show_all
      end

      app.run
    end
  end
end
