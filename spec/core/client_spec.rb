# frozen_string_literal: true

require "spec_helper"

RSpec.describe Soniox::Client do
  def client_with(transport, **options)
    described_class.new(api_key: "explicit-key", transport: transport, **options)
  end

  it "gives explicit credentials precedence and exposes every namespace" do
    client = client_with(FakeTransport.new)

    expect(client.credential_source).to eq(:explicit)
    expect(client.files).to be_a(Soniox::Resources::Files)
    expect(client.stt).to be_a(Soniox::Resources::STT)
    expect(client.tts).to be_a(Soniox::Resources::TTS)
    expect(client.models).to be_a(Soniox::Resources::Models)
    expect(client.tts_models).to be_a(Soniox::Resources::TTSModels)
    expect(client.voices).to be_a(Soniox::Resources::Voices)
    expect(client.usage_logs).to be_a(Soniox::Resources::UsageLogs)
    expect(client.concurrency_limits).to be_a(Soniox::Resources::ConcurrencyLimits)
    expect(client.auth).to be_a(Soniox::Resources::Auth)
    expect(client.webhooks).to be_a(Soniox::Resources::Webhooks)
  end

  it "maps API errors and keeps sensitive payload values redacted" do
    transport = FakeTransport.new.enqueue_json({
                                                 error_type: "bad_request", message: "bad", request_id: "req-1",
                                                 api_key: "never-log", text: "customer content"
                                               }, status: 400)

    expect { client_with(transport).models.list }.to raise_error(Soniox::InvalidRequestError) { |error|
      expect(error.request_id).to eq("req-1")
      expect(error.payload).to include("api_key" => "[REDACTED]", "text" => "[REDACTED]")
    }
  end

  it "instruments metadata without request content" do
    events = []
    configuration = Soniox::Configuration.new
    configuration.instrumenter = ->(name, payload) { events << [name, payload] }
    transport = FakeTransport.new.enqueue_json({models: []}, headers: {"x-request-id" => "r1"})

    described_class.new(api_key: "key", configuration: configuration, transport: transport).models.list

    expect(events).to contain_exactly(["request.soniox", hash_including(status: 200, request_id: "r1")])
    expect(events.to_s).not_to include("key")
  end

  it "never writes credentials, audio, transcripts, or synthesis text to the configured logger" do
    output = StringIO.new
    configuration = Soniox::Configuration.new
    configuration.logger = Logger.new(output)
    transport = FakeTransport.new.enqueue(status: 200, body: "generated-audio")
    client = described_class.new(api_key: "logger-secret", configuration: configuration, transport: transport)

    client.tts.generate(text: "private synthesis text", voice: "Matilda", language: "hr")

    expect(output.string).not_to include(
      "logger-secret",
      "generated-audio",
      "private transcript",
      "private synthesis text"
    )
  end

  it "closes injected transports" do
    transport = FakeTransport.new
    client_with(transport).close
    expect(transport).to be_closed
  end

  it "scopes transport lifetime to a required block" do
    transport = FakeTransport.new
    client = client_with(transport)

    expect(client.with { |yielded| yielded }).to equal(client)
    expect(transport).to be_closed

    unused_transport = FakeTransport.new
    unused_client = client_with(unused_transport)
    expect { unused_client.with }.to raise_error(ArgumentError, "block required")
    expect(unused_transport).not_to be_closed
  end
end
