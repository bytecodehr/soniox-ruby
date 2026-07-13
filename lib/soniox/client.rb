# frozen_string_literal: true

require "uri"
require_relative "transport/httpx"
require_relative "resources"

module Soniox
  class Client
    attr_reader :api_key, :api_base_url, :websocket_base_url, :tts_api_base_url,
                :tts_websocket_base_url, :configuration, :logger, :credential_source

    def initialize(api_key: nil, configuration: Soniox.configuration, transport: nil, **overrides)
      @configuration = configuration.dup
      apply_overrides(overrides)
      @configuration.validate!
      resolved_key, source = api_key ? [api_key, :explicit] : @configuration.resolved_api_key
      raise ValidationError, "Please provide api_key" if resolved_key.to_s.strip.empty?

      @api_key = resolved_key
      @credential_source = source
      @api_base_url = @configuration.api_base_url
      @websocket_base_url = @configuration.websocket_base_url
      @tts_api_base_url = @configuration.tts_api_base_url
      @tts_websocket_base_url = @configuration.tts_websocket_base_url
      @logger = @configuration.logger
      @transport = transport || Transport::HTTPX.new(api_key: @api_key, configuration: @configuration)
      @resources = {}
      @resource_mutex = Mutex.new
    end

    def files = resource(:files, Resources::Files)
    def stt = resource(:stt, Resources::STT)
    def tts = resource(:tts, Resources::TTS)
    def models = resource(:models, Resources::Models)
    def tts_models = resource(:tts_models, Resources::TTSModels)
    def voices = resource(:voices, Resources::Voices)
    def usage_logs = resource(:usage_logs, Resources::UsageLogs)
    def concurrency_limits = resource(:concurrency_limits, Resources::ConcurrencyLimits)
    def auth = resource(:auth, Resources::Auth)

    def webhooks
      @resource_mutex.synchronize do
        @resources[:webhooks] ||= Resources::Webhooks.new(
          webhook_secret: configuration.webhook_secret,
          webhook_header: configuration.webhook_signature_header
        )
      end
    end

    def realtime
      @resource_mutex.synchronize do
        @resources[:realtime] ||= begin
          require_relative "realtime/api"
          Realtime::API.new(self)
        end
      end
    end

    def request(method, path, base: :api, **options)
      url = absolute_url(path, base)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      response = @transport.request(method, url, **options)
      response = Transport::Response.new(**response) if response.is_a?(Hash)
      raise APIError.from_response(response) unless response.success?

      instrument("request.soniox", request_payload(method, path, response, started))
      response
    rescue APIError => error
      instrument("request.soniox", request_payload(method, path, nil, started).merge(
                                     status: error.status, error_type: error.error_type, request_id: error.request_id
                                   ))
      raise
    end

    def instrument(name, payload = {})
      instrumenter = configuration.instrumenter
      if instrumenter.respond_to?(:instrument)
        instrumenter.instrument(name, payload) { block_given? ? yield : nil }
      elsif instrumenter.respond_to?(:call)
        instrumenter.call(name, payload)
        block_given? ? yield : nil
      elsif block_given?
        yield
      end
    end

    def close
      @transport.close if @transport.respond_to?(:close)
      nil
    end

    def with
      raise ArgumentError, "block required" unless block_given?

      yield self
    ensure
      close if block_given?
    end

    private

    def apply_overrides(overrides)
      overrides.each do |name, value|
        writer = "#{name}="
        raise ArgumentError, "unknown client option: #{name}" unless @configuration.respond_to?(writer)

        @configuration.public_send(writer, value) unless value.nil?
      end
    end

    def resource(key, klass)
      @resource_mutex.synchronize { @resources[key] ||= klass.new(self) }
    end

    def absolute_url(path, base)
      return path if path.to_s.match?(%r{\Ahttps?://})

      root = base == :tts ? tts_api_base_url : api_base_url
      "#{root.sub(%r{/\z}, "")}/#{path.to_s.sub(%r{\A/}, "")}"
    end

    def request_payload(method, path, response, started)
      {
        method: method.to_s.upcase,
        path: path.to_s.gsub(%r{/([0-9a-f]{8}-[0-9a-f-]{27,})}i, "/:id"),
        status: response&.status,
        request_id: response&.header("x-request-id"),
        duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(2)
      }.compact
    end
  end
end
