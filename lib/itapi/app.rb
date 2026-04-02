# frozen_string_literal: true

require "gtk3"
require "gtksourceview3"

require_relative "version"
require_relative "window"

module Itapi
  # Entry point: creates the Gtk::Application and opens the initial window.
  module App
    def self.run(file_path = nil)
      # Enable GTK dark theme globally before any widget is created
      Gtk::Settings.default.gtk_application_prefer_dark_theme = true

      app = Gtk::Application.new("io.github.itapitanga.itapi", :flags_none)

      app.signal_connect("activate") do
        window = Itapi::Window.new(app)
        if file_path
          if File.directory?(file_path)
            window.open_directory(File.expand_path(file_path))
          else
            window.open_file(file_path)
          end
        end
        window.show_all
      end

      app.run
    end
  end
end
