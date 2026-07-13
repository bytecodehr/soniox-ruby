# frozen_string_literal: true

require "soniox"

Soniox.configure do |config|
  config.api_key = ENV.fetch("SONIOX_API_KEY")
  config.connect_timeout = 5
  config.read_timeout = 30
end

client = Soniox.client

begin
  client.models.list.models.each { |model| puts model.to_h }
ensure
  client.close
end
