# frozen_string_literal: true

require_relative "lib/itapi/version"

Gem::Specification.new do |spec|
  spec.name          = "itapi"
  spec.version       = Itapi::VERSION
  spec.authors       = ["itapitanga"]
  spec.email         = []

  spec.summary       = "Lightweight desktop text editor built with Ruby and GTK3"
  spec.description   = "itapi is a fast, modern text editor inspired by Cursor/Zed with VS Code-style shortcuts."
  spec.homepage      = "https://github.com/itapitanga/itapi"
  spec.license       = "MIT"

  spec.required_ruby_version = ">= 3.0"

  spec.files = Dir[
    "lib/**/*.rb",
    "assets/**/*",
    "bin/*",
    "*.md",
    "*.gemspec"
  ]

  spec.bindir        = "bin"
  spec.executables   = ["itapi"]

  spec.add_dependency "gtk3", "~> 4.3"
  spec.add_dependency "gtksourceview3", "~> 4.3"
  spec.add_dependency "vte3", "~> 4.3"
end
