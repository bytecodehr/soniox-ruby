# frozen_string_literal: true

require "digest"
require "json"
require "openssl"

module Soniox
  module Resources
    class Webhooks
      DEFAULT_HEADER = "X-Soniox-Webhook-Secret"

      def initialize(webhook_secret: nil, webhook_header: nil)
        @webhook_secret = webhook_secret
        @webhook_header = webhook_header
      end

      def verify_signature(headers, auth: nil)
        name, expected = resolve_auth(auth)
        return true if expected.to_s.empty?

        actual = header_value(headers, name)
        valid = actual && OpenSSL.fixed_length_secure_compare(
          Digest::SHA256.digest(actual.to_s), Digest::SHA256.digest(expected.to_s)
        )
        raise InvalidWebhookSignatureError, "Invalid webhook signature" unless valid

        true
      end

      def unwrap(payload, headers = {}, auth: nil)
        verify_signature(headers, auth: auth)
        parsed = JSON.parse(payload.to_s)
        raise ValidationError, "webhook id is required" if parsed["id"].to_s.empty?
        raise ValidationError, "invalid webhook status" unless %w[completed error].include?(parsed["status"])

        Types::WebhookEvent.new(parsed)
      rescue JSON::ParserError => error
        raise ValidationError.new("Invalid webhook JSON", details: error.message)
      end

      def webhook_payload(webhook_url, auth: nil)
        raise ValidationError, "webhook_url is required" if webhook_url.to_s.empty?

        payload = {webhook_url: webhook_url}
        name, value = resolve_auth(auth)
        unless value.to_s.empty?
          payload[:webhook_auth_header_name] = name
          payload[:webhook_auth_header_value] = value
        end
        payload
      end

      private

      def resolve_auth(auth)
        if auth
          hash = auth.respond_to?(:to_h) ? auth.to_h : auth
          return [hash[:name] || hash["name"], hash[:value] || hash["value"]]
        end

        [
          @webhook_header || ENV["SONIOX_API_WEBHOOK_HEADER"] || DEFAULT_HEADER,
          @webhook_secret || ENV["SONIOX_API_WEBHOOK_SECRET"]
        ]
      end

      def header_value(headers, name)
        pair = headers.to_h.find { |key, _value| key.to_s.casecmp?(name.to_s) }
        value = pair&.last
        value.is_a?(Array) ? value.first : value
      end
    end
  end

  Webhooks = Resources::Webhooks
end
