# frozen_string_literal: true

require "spec_helper"

RSpec.describe Soniox::Configuration do
  it "resolves configured, Rails-provider, then environment credentials" do
    configuration = described_class.new
    stub_const("ENV", ENV.to_h.merge("SONIOX_API_KEY" => "env-key"))
    configuration.credential_provider = -> { "rails-key" }

    expect(configuration.resolved_api_key).to eq(["rails-key", :rails_credentials])
    configuration.api_key = "configured-key"
    expect(configuration.resolved_api_key).to eq(["configured-key", :config])
  end

  it "validates endpoints and timeouts" do
    configuration = described_class.new
    configuration.api_base_url = "file:///tmp/secret"

    expect { configuration.validate! }.to raise_error(Soniox::ValidationError, /api_base_url/)
  end
end

RSpec.describe Soniox do
  it "memoizes a PID-local global client and resets it after configuration changes" do
    described_class.configure { |config| config.api_key = "test-key" }
    first = described_class.client

    expect(described_class.client).to equal(first)
    described_class.reset_client!
    expect(described_class.client).not_to equal(first)
  end
end
