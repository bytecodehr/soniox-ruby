# frozen_string_literal: true

require "spec_helper"

RSpec.describe Soniox::Resources::Webhooks do
  subject(:webhooks) { described_class.new(webhook_secret: "secret", webhook_header: "X-Hook") }

  it "verifies headers case-insensitively and unwraps typed events" do
    event = webhooks.unwrap('{"id":"t1","status":"completed"}', {"x-hook" => "secret"})

    expect(event).to be_a(Soniox::Types::WebhookEvent)
    expect(event.id).to eq("t1")
  end

  it "rejects invalid signatures without leaking the expected secret" do
    expect { webhooks.verify_signature({"X-Hook" => "wrong"}) }
      .to raise_error(Soniox::InvalidWebhookSignatureError, "Invalid webhook signature")
  end

  it "builds webhook configuration fields" do
    expect(webhooks.webhook_payload("https://example.test/hook")).to eq(
      webhook_url: "https://example.test/hook",
      webhook_auth_header_name: "X-Hook",
      webhook_auth_header_value: "secret"
    )
  end
end
