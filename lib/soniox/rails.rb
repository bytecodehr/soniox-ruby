# frozen_string_literal: true

require "uri"
require_relative "version"
require_relative "errors"
require_relative "configuration"

module Soniox
  module Rails
    FILTER_PARAMETERS = %i[
      api_key soniox_api_key authorization webhook_secret soniox_webhook_secret
      webhook_signature webhook_auth_header_value
    ].freeze

    module_function

    def install!(application = ::Rails.application)
      configuration = Soniox.configuration
      install_credential_provider(configuration, application)
      install_logger(configuration)
      install_instrumenter(configuration)
      install_parameter_filters(application)
      configuration
    end

    def install_credential_provider(configuration, application)
      configuration.credential_provider ||= lambda do
        application.credentials.dig(:soniox, :api_key)
      rescue KeyError, NoMethodError
        nil
      end
    end

    def install_logger(configuration)
      configuration.logger = ::Rails.logger if ::Rails.respond_to?(:logger) && ::Rails.logger
    end

    def install_instrumenter(configuration)
      configuration.instrumenter ||= lambda do |name, payload = {}, &block|
        ::ActiveSupport::Notifications.instrument(name, payload, &block)
      end
    end

    def install_parameter_filters(application)
      filters = application.config.filter_parameters
      filters.concat(FILTER_PARAMETERS.reject { |parameter| filters.include?(parameter) })
    end

    class Doctor
      def initialize(configuration: Soniox.configuration)
        @configuration = configuration
      end

      def report
        key, source = @configuration.resolved_api_key
        validation_error = nil
        begin
          @configuration.validate!
        rescue Soniox::ValidationError => e
          validation_error = e.message
        end

        {
          credential: key ? "configured" : "missing",
          credential_source: source.to_s,
          api_host: host(@configuration.api_base_url),
          stt_websocket_host: host(@configuration.websocket_base_url),
          tts_api_host: host(@configuration.tts_api_base_url),
          tts_websocket_host: host(@configuration.tts_websocket_base_url),
          gem_version: Soniox::VERSION,
          ruby_version: RUBY_VERSION,
          rails_version: defined?(::Rails::VERSION) ? ::Rails::VERSION::STRING : nil,
          default_stt_model: "stt-rt-v5",
          default_tts_model: "tts-rt-v1",
          local_validation: validation_error || "ok"
        }.freeze
      end

      def render
        report.map do |key, value|
          format("%<key>-24s %<value>s", key: key, value: value || "not loaded")
        end.join("\n")
      end

      private

      def host(value)
        URI.parse(value.to_s).host
      rescue URI::InvalidURIError
        "invalid"
      end
    end
  end
end
