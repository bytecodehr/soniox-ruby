# frozen_string_literal: true

require "rails"
require "soniox"
require "soniox/railtie"

module SonioxDummy
  class Application < Rails::Application
    config.root = File.expand_path("..", __dir__)
    config.eager_load = false
    config.secret_key_base = "offline-dummy-secret-key-base"
    config.logger = Logger.new(File::NULL)

    def credentials
      {soniox: {api_key: "dummy-rails-credential"}}
    end
  end
end
