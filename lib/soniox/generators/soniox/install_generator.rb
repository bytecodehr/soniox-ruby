# frozen_string_literal: true

require "rails/generators"

module Soniox
  module Generators
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      desc "Creates a Soniox initializer (credentials remain in Rails encrypted credentials)"

      def copy_initializer
        template "soniox.rb.tt", "config/initializers/soniox.rb"
      end
    end
  end
end
