# frozen_string_literal: true

require "json"
require "fileutils"

module Itapi
  # Persists and retrieves the list of recently opened files (~/.config/itapi/recent_files.json).
  module RecentFiles
    MAX = 20
    CONFIG_DIR = File.expand_path("~/.config/itapi")
    PATH = File.join(CONFIG_DIR, "recent_files.json")

    def self.all
      return [] unless File.exist?(PATH)

      paths = JSON.parse(File.read(PATH))
      paths.select { |p| File.exist?(p) }
    rescue StandardError
      []
    end

    def self.push(path)
      list = all
      list.unshift(File.expand_path(path))
      list.uniq!
      list = list.first(MAX)
      FileUtils.mkdir_p(CONFIG_DIR)
      # Atomic write: write to .tmp then rename to avoid corruption on crash
      tmp = "#{PATH}.tmp"
      File.write(tmp, JSON.generate(list))
      File.rename(tmp, PATH)
    rescue StandardError
      # Non-critical — never crash the app over recent files
    end
  end
end
