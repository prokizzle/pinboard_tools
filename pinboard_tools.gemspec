# frozen_string_literal: true

require_relative "lib/pinboard_tools/version"

Gem::Specification.new do |spec|
  spec.name = "pinboard_tools"
  spec.version = PinboardTools::VERSION
  spec.authors = ["Nick Prokesch"]
  spec.email = ["nick@prokes.ch"]
  spec.summary = "A helpful organizer for your existing Pinboard bookmarks"
  spec.description = "Tags Pinboard bookmarks from page metadata or Claude, reports dead links, " \
                     "and imports the Safari Reading List."
  spec.homepage = "https://github.com/prokizzle/pinboard_tools"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.files = Dir["lib/**/*.rb", "bin/*", "README.md", "CHANGELOG.md", "LICENSE.txt"]
  spec.require_paths = ["lib"]
  spec.bindir = "bin"
  spec.executables = ["pinboard_tools"]

  spec.add_dependency "anthropic", "~> 2.25"
  spec.add_dependency "CFPropertyList", "~> 4.0"
  spec.add_dependency "nokogiri", "~> 1.20"
  spec.add_dependency "thor", "~> 1.5"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["rubygems_mfa_required"] = "true"
end
