# frozen_string_literal: true

# Copy the non-secret options you need to config/initializers/soniox.rb.
# Keep `soniox.api_key` in Rails encrypted credentials; the Railtie resolves it
# lazily and falls back to SONIOX_API_KEY only when the credential is missing.
Soniox.configure do |config|
  config.connect_timeout = 5
  config.read_timeout = 30
  config.write_timeout = 30
  config.logger = Rails.logger
end
