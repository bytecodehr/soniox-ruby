# frozen_string_literal: true

require "soniox"

client = Soniox.client

begin
  client.models.list
rescue Soniox::AuthenticationError
  warn "Soniox rejected the configured credential"
rescue Soniox::RateLimitError => error
  warn "Soniox rate limit reached (request #{error.request_id || "unknown"})"
rescue Soniox::ConnectionError => error
  warn "Soniox connection failed: #{error.message}"
ensure
  client.close
end
