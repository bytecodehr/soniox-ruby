# frozen_string_literal: true

module Soniox
  module Resources
    class Base
      def initialize(client)
        @client = client
      end

      private

      attr_reader :client

      def request_get(path, params: nil, type: Types::Object)
        parse(client.request("GET", path, params: compact(params)), type)
      end

      def request_post(path, json: nil, data: nil, files: nil, type: Types::Object, base: :api, retry_policy: nil,
                       stream: false)
        response = client.request("POST", path, json: compact(json), data: compact(data), files: files,
                                                base: base, retry_policy: retry_policy, stream: stream)
        type ? parse(response, type) : response
      end

      def request_delete(path)
        client.request("DELETE", path)
        nil
      end

      def parse(response, type)
        type.new(response.json)
      rescue JSON::ParserError => error
        raise APIError.new("Soniox returned invalid JSON", status: response.status, details: error.message)
      end

      def config_hash(config)
        raw = case config
              when nil then {}
              when Types::Value then config.to_h
              when Hash then config
              else
                raise ValidationError, "config must be a Hash or Soniox::Types::Value"
              end
        normalize_config_keys(raw)
      end

      def normalize_config_keys(config)
        config.each_with_object({}) do |(key, value), normalized|
          raise ValidationError, "config keys must be Strings or Symbols" unless key.respond_to?(:to_sym)

          normalized_key = key.to_sym
          raise ValidationError, "config contains duplicate key #{normalized_key.inspect}" if normalized.key?(normalized_key)

          normalized[normalized_key] = value
        end
      end

      def compact(hash)
        return nil if hash.nil?

        hash.to_h.each_with_object({}) do |(key, value), result|
          next if value.nil?

          result[key] = value.is_a?(Types::Value) ? value.to_h : value
        end
      end

      def validate_limit!(limit, maximum: 1000)
        return if limit.is_a?(Integer) && limit.between?(1, maximum)

        raise ValidationError, "limit must be between 1 and #{maximum}"
      end

      def validate_id!(value, name)
        raise ValidationError, "#{name} is required" if value.to_s.strip.empty?
      end
    end
  end
end
