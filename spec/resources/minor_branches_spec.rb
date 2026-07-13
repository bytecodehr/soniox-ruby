# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"

RSpec.describe "Soniox minor lifecycle branches" do
  let(:transport) { FakeTransport.new }
  let(:client) { Soniox::Client.new(api_key: "key", transport: transport) }

  it "leaves caller-owned upload IO open and safely handles normalization failure" do
    transport
      .enqueue_json({id: "f1", filename: "owned.raw", size: 3, created_at: "2026-07-13T00:00:00Z"})
      .enqueue_json({
                      id: "v1", name: "Owned", filename: "owned.raw",
                      created_at: "2026-07-13T00:00:00Z", models: []
                    })
    file_io = StringIO.new("raw")
    voice_io = StringIO.new("raw")

    expect(client.files.upload(file_io, filename: "owned.raw").id).to eq("f1")
    expect(client.voices.create(voice_io, name: "Owned", filename: "owned.raw").id).to eq("v1")
    expect(file_io).not_to be_closed
    expect(voice_io).not_to be_closed
    expect { client.files.upload(Object.new) }.to raise_error(Soniox::ValidationError)
  end

  it "detects a repeated usage cursor" do
    transport
      .enqueue_json({usage_logs: [], next_page_cursor: "same"})
      .enqueue_json({usage_logs: [], next_page_cursor: "same"})

    expect do
      client.usage_logs.each(start_time: "start", end_time: "end").to_a
    end.to raise_error(Soniox::StateError, /cursor repeated/)
  end

  it "accepts string-key webhook auth and non-array header values" do
    webhooks = Soniox::Resources::Webhooks.new
    auth = {"name" => "X-Custom", "value" => "shared"}

    expect(webhooks.verify_signature({"x-custom" => "shared"}, auth: auth)).to be(true)
    expect(webhooks.webhook_payload("https://example.test/hook", auth: auth)).to include(
      webhook_auth_header_name: "X-Custom",
      webhook_auth_header_value: "shared"
    )
  end

  it "converts nested typed values before sending config" do
    transport.enqueue_json({
                             id: "t1", status: "queued", model: "stt-async-v5", filename: "a.raw",
                             created_at: "2026-07-13T00:00:00Z"
                           })
    context = Soniox::Types::Object.new(terms: ["SayTrue"])

    client.stt.create(file_id: "f1", config: {context: context})

    expect(transport.requests.first.options.dig(:json, :context)).to eq(terms: ["SayTrue"])
  end

  it "does not hide the original file-open error behind ensure cleanup" do
    transport.enqueue(status: 200, body: "unused")

    expect do
      client.tts.generate_to_file(
        "/definitely/missing/directory/out.raw", text: "Bok", voice: "voice", language: "hr"
      )
    end.to raise_error(Errno::ENOENT)
  end

  it "covers buffered empty responses and idempotent event queues" do
    response = Soniox::Transport::Response.new(status: 204, body: "")
    queue = Soniox::Realtime::EventQueue.new

    expect(response.body).to eq("")
    expect(response.each_chunk.to_a).to eq([])
    expect(queue.close).to be(true)
    expect(queue.close).to be(false)
    expect(queue.push(:late)).to be(false)
    expect(queue.pop).to be_nil
  end

  it "preserves non-hash token values and appends custom realtime endpoint paths" do
    event = Soniox::Realtime::Event.new(type: :result, tokens: ["raw-token"])
    stt_socket = FakeRealtimeSocketFactory.new
    tts_socket = FakeRealtimeSocketFactory.new
    custom = Soniox::Client.new(
      api_key: "key",
      transport: FakeTransport.new,
      websocket_base_url: "wss://stt.example.test",
      tts_websocket_base_url: "wss://tts.example.test"
    )

    stt = custom.realtime.stt.connect(socket_factory: stt_socket)
    tts = custom.realtime.tts.connect(socket_factory: tts_socket)

    expect(event.tokens).to eq(["raw-token"])
    expect(stt_socket.socket.url).to eq("wss://stt.example.test/transcribe-websocket")
    expect(tts_socket.socket.url).to eq("wss://tts.example.test/tts-websocket")
  ensure
    stt&.close
    tts&.close
  end
end
