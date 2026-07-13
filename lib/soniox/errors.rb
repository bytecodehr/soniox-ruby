# frozen_string_literal: true

require "json"
require_relative "redactor"

module Soniox
  class Error < StandardError
    attr_reader :status, :error_type, :request_id, :details, :payload

    def initialize(message = nil, status: nil, error_type: nil, request_id: nil, details: nil, payload: nil)
      super(message)
      @status = status
      @error_type = error_type
      @request_id = request_id
      @details = details
      @payload = Redactor.call(payload) if payload
    end
  end

  class ValidationError < Error; end

  class APIError < Error
    class << self
      def from_response(response)
        payload = response.json
        payload = {} unless payload.is_a?(Hash)
        status = response.status
        klass = case status
                when 400 then InvalidRequestError
                when 401, 403 then AuthenticationError
                when 404 then NotFoundError
                when 409 then ConflictError
                when 429 then RateLimitError
                when 500..599 then ServerError
                else APIError
                end
        message = payload["message"] || payload["error_message"] || "Soniox API request failed"
        klass.new(
          message,
          status: status,
          error_type: payload["error_type"] || payload["error_code"],
          request_id: payload["request_id"] || response.header("x-request-id"),
          details: payload["validation_errors"],
          payload: payload
        )
      rescue JSON::ParserError
        APIError.new("Soniox API request failed", status: response.status, request_id: response.header("x-request-id"))
      end
    end
  end

  class AuthenticationError < APIError; end
  class InvalidRequestError < APIError; end
  class NotFoundError < APIError; end
  class ConflictError < APIError; end
  class RateLimitError < APIError; end
  class ServerError < APIError; end
  class ConnectionError < Error; end
  class RealtimeError < Error; end
  class StateError < Error; end
  class InvalidWebhookSignatureError < Error; end

  # Compatibility with the official Python SDK's names.
  SonioxError = Error
  SonioxValidationError = ValidationError
  SonioxAPIError = APIError
  SonioxAuthenticationError = AuthenticationError
  SonioxInvalidRequestError = InvalidRequestError
  SonioxNotFoundError = NotFoundError
  SonioxConflictError = ConflictError
  SonioxRateLimitError = RateLimitError
  SonioxServerError = ServerError
  SonioxRealtimeError = RealtimeError
end
