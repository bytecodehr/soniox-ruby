# frozen_string_literal: true

require "soniox"

# Framework-neutral sketch. In Rails, pass request.raw_post and request.headers.
payload_path = ARGV.fetch(0) { abort "usage: #{$PROGRAM_NAME} PAYLOAD_JSON RECEIVED_SECRET" }
received_secret = ARGV.fetch(1)
expected_secret = ENV.fetch("SONIOX_WEBHOOK_SECRET")
headers = {"X-Soniox-Webhook-Secret" => received_secret}

event = Soniox.client.webhooks.unwrap(
  File.binread(payload_path),
  headers,
  auth: {name: "X-Soniox-Webhook-Secret", value: expected_secret}
)

puts "verified transcription #{event.id}: #{event.status}"
