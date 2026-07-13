# frozen_string_literal: true

require_relative "lib/soniox/version"

Gem::Specification.new do |spec|
  spec.name = "soniox-ruby"
  spec.version = Soniox::VERSION
  spec.authors = ["Soniox Ruby contributors"]

  spec.summary = "Unofficial community Ruby SDK for the Soniox API"
  spec.description = <<~DESCRIPTION.strip
    A community-maintained, unofficial Ruby client for Soniox REST and realtime
    speech APIs, with optional Rails integration.
  DESCRIPTION
  spec.license = "Apache-2.0"
  spec.homepage = "https://github.com/bytecodehr/soniox-ruby"
  spec.required_ruby_version = Gem::Requirement.new(">= 3.3")

  spec.metadata = {
    "source_code_uri" => "https://github.com/bytecodehr/soniox-ruby",
    "changelog_uri" => "https://github.com/bytecodehr/soniox-ruby/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "https://github.com/bytecodehr/soniox-ruby/issues",
    "documentation_uri" => "https://github.com/bytecodehr/soniox-ruby#readme",
    "rubygems_mfa_required" => "true",
    # Publishing is intentionally disabled until Soniox approves the name or
    # accepts ownership of the project.
    "allowed_push_host" => "https://rubygems.example.invalid"
  }

  spec.files = Dir.chdir(__dir__) do
    Dir[
      "lib/**/*",
      "sig/**/*",
      "examples/**/*",
      "LICENSE",
      "NOTICE",
      "README.md",
      "CHANGELOG.md",
      "CODE_OF_CONDUCT.md",
      "CONTRIBUTING.md",
      "SECURITY.md"
    ].select { |path| File.file?(path) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "async-websocket", "~> 0.30"
  # logger and base64 are bundled (not default) gems on modern Rubies, so an
  # isolated gem install no longer provides them implicitly.
  spec.add_dependency "base64", ">= 0.2"
  spec.add_dependency "httpx", "~> 1.8"
  spec.add_dependency "logger", "~> 1.6"

  spec.add_development_dependency "appraisal", "~> 2.5"
  spec.add_development_dependency "rails", ">= 7.1", "< 8.2"
  spec.add_development_dependency "rake", "~> 13.2"
  spec.add_development_dependency "rbs", "~> 3.8"
  spec.add_development_dependency "rspec", "~> 3.13"
  spec.add_development_dependency "rubocop", "~> 1.75"
  spec.add_development_dependency "simplecov", "~> 0.22"
  spec.add_development_dependency "steep", "~> 1.10"
  spec.add_development_dependency "webmock", "~> 3.25"
  spec.add_development_dependency "yard", "~> 0.9"
end
