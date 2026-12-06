# frozen_string_literal: true

require_relative "lib/zettel_box/version"

Gem::Specification.new do |spec|
  spec.name = "zettel-box-ruby"
  spec.version = ZettelBox::VERSION
  spec.authors = ["Rodrigo Haenggi"]
  spec.email = ["rodrigo@witer.ch"]

  spec.summary = "Ruby client for the zettel.box API"
  spec.description = "A small, Rails-independent wrapper for the current Zettel.Box /api/v1 HTTP API."
  spec.homepage = "https://github.com/codegestalt/zettel-box-ruby"
  spec.license = "MIT"

  spec.required_ruby_version = ">= 3.0.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.glob("lib/**/*.rb") + Dir.glob("docs/*.md") + %w[README.md LICENSE.txt bin/test_connection script/verify_current_api.rb]
  spec.require_paths = ["lib"]

  spec.add_dependency "net-http", ">= 0.1", "< 1"
  spec.add_dependency "json", ">= 2.5", "< 4"
  spec.add_dependency "base64", ">= 0.1", "< 1"
  spec.add_dependency "securerandom", ">= 0.1", "< 1"
end
