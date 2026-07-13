# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Soniox REST edge workflows" do
  let(:transport) { FakeTransport.new }
  let(:client) { Soniox::Client.new(api_key: "key", transport: transport) }

  it "reports missing and invalid OpenAPI bindings" do
    missing = [["get", "/v1/not-bound"]]
    expect(Soniox::Resources.binding_errors(missing)).to eq([
                                                              "missing binding for GET /v1/not-bound"
                                                            ])

    bindings = Soniox::Resources::OPENAPI_BINDINGS.merge(
      ["get", "/v1/broken"] => "files.not_a_method"
    ).freeze
    stub_const("Soniox::Resources::OPENAPI_BINDINGS", bindings)
    expect(Soniox::Resources.binding_errors([["get", "/v1/broken"]])).to eq([
                                                                              'invalid binding "files.not_a_method" for GET /v1/broken'
                                                                            ])
  end

  it "rejects duplicate normalized config keys" do
    expect do
      client.tts.generate(text: "Bok", voice: "Matilda", config: {"speed" => 1.0, speed: 0.9})
    end.to raise_error(Soniox::ValidationError, /duplicate key :speed/)
  end

  it "keeps caller-owned upload IO open" do
    file_io = StringIO.new("audio")
    voice_io = StringIO.new("voice")
    transport
      .enqueue_json({id: "file-1", filename: "audio.raw"})
      .enqueue_json({id: "voice-1", name: "Voice"})

    client.files.upload(file_io, filename: "audio.raw")
    client.voices.create(voice_io, name: "Voice", filename: "voice.raw")

    expect(file_io).not_to be_closed
    expect(voice_io).not_to be_closed
  end

  it "does not mask invalid upload errors during ensure cleanup" do
    expect { client.files.upload(Object.new) }.to raise_error(Soniox::ValidationError, /file must/)
    expect { client.voices.create(Object.new, name: "Voice") }.to raise_error(Soniox::ValidationError, /file must/)
  end

  it "destroys transcription pages without trying to delete an absent source file" do
    transport
      .enqueue_json({transcriptions: [{id: "t1", status: "completed", file_id: nil}], next_page_cursor: nil})
      .enqueue(status: 204, body: "")

    expect(client.stt.destroy_all(limit: 10)).to be_nil
    expect(transport.requests.map(&:url)).to eq([
                                                  "https://api.soniox.com/v1/transcriptions",
                                                  "https://api.soniox.com/v1/transcriptions/t1"
                                                ])
  end

  it "returns a completed transcription without cleanup by default" do
    transport
      .enqueue_json({id: "t1", status: "queued", file_id: "f1"})
      .enqueue_json({id: "t1", status: "completed", file_id: "f1"})

    result = client.stt.transcribe_and_wait(file_id: "f1", wait_interval: 0)

    expect(result.id).to eq("t1")
    expect(transport.requests.map(&:method)).to eq(%w[POST GET])
  end

  it "does not mask an output-open failure during TTS cleanup" do
    invalid_path = Object.new
    def invalid_path.to_s = "/definitely/missing/soniox/audio.raw"

    expect do
      client.tts.generate_to_file(invalid_path, text: "Bok", voice: "Matilda")
    end.to raise_error(Errno::ENOENT)
  end

  it "supports explicit webhook auth objects and missing signature headers" do
    auth = Class.new do
      def [](key)
        {name: "X-Custom", value: "secret"}[key]
      end
    end.new
    webhooks = Soniox::Resources::Webhooks.new

    expect(webhooks.webhook_payload("https://offline.test/hook", auth: auth)).to include(
      webhook_auth_header_name: "X-Custom",
      webhook_auth_header_value: "secret"
    )
    expect do
      webhooks.verify_signature({}, auth: auth)
    end.to raise_error(Soniox::InvalidWebhookSignatureError)
  end
end
