# frozen_string_literal: true

require_relative "lib/zettel_box/version"

Gem::Specification.new do |spec|
  spec.name = "zettel_box"
  spec.version = ZettelBox::VERSION
  spec.authors = ["Rodrigo Haenggi"]
  spec.email = ["rodrigo@witer.ch"]

  spec.summary = "Ruby client for the zettel.box API"
  spec.description = "A gem-ready HTTP client for interacting with the zettel.box REST API."
  spec.homepage = "https://github.com/codegestalt/zettel-box-ruby"
  spec.license = "MIT"

  spec.required_ruby_version = ">= 3.0.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.glob("lib/**/*") + %w[README.md LICENSE.txt]
  spec.require_paths = ["lib"]

  spec.add_dependency "httparty", "~> 0.20"
  spec.add_dependency "json", "~> 2.0"
end
