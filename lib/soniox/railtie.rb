# frozen_string_literal: true

require "rails/railtie"
require_relative "rails"

module Soniox
  class Railtie < ::Rails::Railtie
    initializer "soniox.configure_rails" do |application|
      Soniox::Rails.install!(application)
    end

    rake_tasks do
      load File.expand_path("../tasks/soniox.rake", __dir__)
    end

    generators do
      require_relative "generators/soniox/install_generator"
    end
  end
end
