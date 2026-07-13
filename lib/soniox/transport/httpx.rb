# frozen_string_literal: true

require_relative "response"
require "delegate"
require "time"

module Soniox
  module Transport
    class HTTPX
      SAFE_METHODS = %w[GET HEAD].freeze

      class MultipartUpload < SimpleDelegator
        attr_reader :filename, :content_type

        def initialize(io, filename:, content_type:)
          super(io)
          @filename = filename
          @content_type = content_type
        end
      end

      def initialize(api_key:, configuration:, session: nil)
        require "httpx"
        @configuration = configuration
        @sleeper = configuration.sleeper
        @session = session || ::HTTPX.plugin(:stream).with(
          headers: {"Authorization" => "Bearer #{api_key}"},
          timeout: {
            connect_timeout: configuration.connect_timeout,
            operation_timeout: [configuration.read_timeout, configuration.write_timeout].max,
            read_timeout: configuration.read_timeout,
            write_timeout: configuration.write_timeout
          }
        )
      end

      def request(method, url, params: nil, json: nil, data: nil, files: nil, retry_policy: nil, stream: false)
        attempts = 0
        loop do
          attempts += 1
          begin
            options = {}
            options[:params] = compact(params) if params
            options[:json] = json if json
            if files
              options[:form] = multipart_form(data, files)
            elsif data
              options[:form] = compact(data)
            end
            options[:stream] = true if stream
            raw = @session.request(method.to_s.upcase, url, **options)
            raise raw.error if error_response?(raw)

            response = build_response(raw, stream)
            if retryable_status?(response, method, retry_policy, attempts)
              @sleeper.call(retry_after(response))
              next
            end
            return response
          rescue StandardError => error
            raise if error.is_a?(Soniox::Error)
            next if retryable_connection_error?(error, method, attempts)

            raise ConnectionError.new("Unable to connect to Soniox", details: error.class.name)
          end
        end
      end

      def close
        @session.close
      rescue NoMethodError
        nil
      end

      private

      def multipart_form(data, files)
        form = compact(data || {})
        files.each do |name, upload|
          filename, io, content_type = upload
          form[name] = MultipartUpload.new(
            io,
            filename: filename,
            content_type: content_type || "application/octet-stream"
          )
        end
        form
      end

      def compact(hash)
        hash.to_h.compact
      end

      def retryable_status?(response, method, policy, attempts)
        return false unless response.status == 429 && policy && safe_method?(method)

        max_attempts = policy.is_a?(Hash) ? policy.fetch(:max_attempts, 2) : 2
        attempts < max_attempts
      end

      def retry_after(response)
        header = response.header("retry-after")
        value = Float(header || 0)
        [value, @configuration.max_retry_after].min
      rescue ArgumentError
        seconds = Time.httpdate(header.to_s) - Time.now
        seconds.clamp(0, @configuration.max_retry_after)
      rescue TypeError
        0
      end

      def build_response(raw, stream)
        options = {status: raw.status, headers: raw.headers.to_h}
        stream ? Response.new(**options, body: nil, chunks: stream_chunks(raw)) : Response.new(**options, body: raw.to_s)
      end

      def stream_chunks(raw)
        Enumerator.new do |output|
          raw.each { |chunk| output << chunk }
        rescue StandardError => error
          raise if error.is_a?(Soniox::Error)

          raise ConnectionError.new("Soniox response stream was interrupted", details: error.class.name)
        end
      end

      def error_response?(raw)
        defined?(::HTTPX::ErrorResponse) && raw.is_a?(::HTTPX::ErrorResponse)
      end

      def retryable_connection_error?(error, method, attempts)
        safe_method?(method) && preconnect_error?(error) && attempts <= @configuration.max_retries
      end

      def preconnect_error?(error)
        error.is_a?(::HTTPX::ConnectionError) ||
          error.is_a?(::HTTPX::ConnectTimeoutError) ||
          error.is_a?(::HTTPX::PoolTimeoutError) ||
          error.is_a?(::HTTPX::ResolveError) ||
          error.is_a?(::HTTPX::ResolveTimeoutError)
      end

      def safe_method?(method)
        SAFE_METHODS.include?(method.to_s.upcase)
      end
    end
  end
end
