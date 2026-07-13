# frozen_string_literal: true

require "logger"
require "uri"

module Soniox
  class Configuration
    DEFAULT_API_BASE_URL = "https://api.soniox.com/v1"
    DEFAULT_WEBSOCKET_BASE_URL = "wss://stt-rt.soniox.com/transcribe-websocket"
    DEFAULT_TTS_API_BASE_URL = "https://tts-rt.soniox.com"
    DEFAULT_TTS_WEBSOCKET_BASE_URL = "wss://tts-rt.soniox.com/tts-websocket"

    attr_accessor :api_key, :api_base_url, :websocket_base_url, :tts_api_base_url,
                  :tts_websocket_base_url, :webhook_secret, :webhook_signature_header,
                  :connect_timeout, :read_timeout, :write_timeout, :max_retries,
                  :max_retry_after, :logger, :instrumenter, :credential_provider, :sleeper

    def initialize
      @api_base_url = DEFAULT_API_BASE_URL
      @websocket_base_url = DEFAULT_WEBSOCKET_BASE_URL
      @tts_api_base_url = DEFAULT_TTS_API_BASE_URL
      @tts_websocket_base_url = DEFAULT_TTS_WEBSOCKET_BASE_URL
      @webhook_signature_header = "X-Soniox-Webhook-Secret"
      @connect_timeout = 5.0
      @read_timeout = 30.0
      @write_timeout = 30.0
      @max_retries = 2
      @max_retry_after = 30.0
      @logger = Logger.new(File::NULL)
      @instrumenter = nil
      @credential_provider = nil
      @sleeper = ->(seconds) { sleep(seconds) }
    end

    def resolved_api_key
      return [api_key, :config] if present?(api_key)

      credential = credential_provider&.call
      return [credential, :rails_credentials] if present?(credential)

      env_key = ENV["SONIOX_API_KEY"]
      return [env_key, :env] if present?(env_key)

      [nil, :missing]
    end

    def validate!
      validate_url!(api_base_url, %w[http https], :api_base_url)
      validate_url!(tts_api_base_url, %w[http https], :tts_api_base_url)
      validate_url!(websocket_base_url, %w[ws wss], :websocket_base_url)
      validate_url!(tts_websocket_base_url, %w[ws wss], :tts_websocket_base_url)
      %i[connect_timeout read_timeout write_timeout].each do |name|
        raise ValidationError, "#{name} must be positive" unless public_send(name).to_f.positive?
      end
      self
    end

    private

    def present?(value)
      value.is_a?(String) ? !value.strip.empty? : !value.nil?
    end

    def validate_url!(value, schemes, name)
      uri = URI.parse(value.to_s)
      return if schemes.include?(uri.scheme) && uri.host

      raise ValidationError, "#{name} must be an absolute #{schemes.join('/')} URL"
    rescue URI::InvalidURIError
      raise ValidationError, "#{name} is invalid"
    end
  end
end
