# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"
require_relative "../support/fake_realtime_socket"

RSpec.describe "realtime lifecycle edges" do
  let(:client) { FakeRealtimeClient.new }

  it "validates STT construction, pre-connect operations, and idempotent close" do
    expect do
      Soniox::Realtime::STTSession.new(api_key: nil, url: "wss://example.test")
    end.to raise_error(Soniox::ValidationError, /api_key/)

    session = Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test")
    expect { session.push("audio") }.to raise_error(Soniox::StateError)
    expect { session.finalize }.to raise_error(Soniox::StateError)
    expect { session.keep_alive }.to raise_error(Soniox::StateError)
    expect(session.close.close.state).to eq(:closed)
  end

  it "validates STT formats, identifiers, language hints, and endpoint tuning" do
    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {model: nil})
    end.to raise_error(Soniox::ValidationError, /model/)
    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {audio_format: "unknown"})
    end.to raise_error(Soniox::ValidationError, /audio_format/)
    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {client_reference_id: "x" * 257})
    end.to raise_error(Soniox::ValidationError, /client_reference_id/)
    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {language_hints: %w[hr eng]})
    end.to raise_error(Soniox::ValidationError, /language hints/)
    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {endpoint_latency_adjustment_level: 1.5})
    end.to raise_error(Soniox::ValidationError, /endpoint_latency/)

    config = {audio_format: "wav", sample_rate: nil, num_channels: nil,
              max_endpoint_delay_ms: 500, endpoint_sensitivity: -1.0,
              endpoint_latency_adjustment_level: 3}
    expect(Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                            config: config).config).to include(config)
  end

  it "keeps STT socket errors and closes idempotent" do
    factory = FakeRealtimeSocketFactory.new
    session = Soniox::Realtime::STT.new(client).connect(socket_factory: factory)
    error = Soniox::RealtimeError.new("provider disconnected")
    factory.socket.fail_with(error)
    factory.socket.fail_with(error)

    expect(session.next_event(timeout: 0.1).error).to equal(error)
    expect(session.state).to eq(:failed)

    other_factory = FakeRealtimeSocketFactory.new
    other = Soniox::Realtime::STT.new(client).connect(socket_factory: other_factory)
    other_factory.socket.close
    other_factory.socket.close
    expect(other.state).to eq(:closed)
  end

  it "validates TTS connection state and makes pause, resume, and close idempotent" do
    expect do
      Soniox::Realtime::TTSConnection.new(api_key: nil, url: "wss://example.test")
    end.to raise_error(Soniox::ValidationError, /api_key/)

    pending = Soniox::Realtime::TTSConnection.new(api_key: "key", url: "wss://example.test")
    expect { pending.keep_alive }.to raise_error(Soniox::StateError)
    expect { pending.pause }.to raise_error(Soniox::StateError)
    expect { pending.resume }.to raise_error(Soniox::StateError)
    expect { pending.stream(language: "hr", voice: "Maya") }.to raise_error(Soniox::StateError)

    factory = FakeRealtimeSocketFactory.new
    connection = Soniox::Realtime::TTS.new(client).connect(socket_factory: factory)
    stream = connection.stream(language: "hr", voice: "Maya", stream_id: "close-me")
    expect(connection.pause.pause.resume.resume).to equal(connection)
    expect(connection.close.close.state).to eq(:closed)
    expect(connection.active_streams).to be_empty
    expect(stream).to be_terminated
  end

  it "validates all realtime TTS stream identity and output settings" do
    factory = FakeRealtimeSocketFactory.new
    connection = Soniox::Realtime::TTS.new(client).connect(socket_factory: factory)
    invalid = [
      {language: "", voice: "Maya"},
      {language: "hr", voice: ""},
      {language: "hr", voice: "Maya", stream_id: ""},
      {language: "hr", voice: "Maya", stream_id: "x" * 257},
      {language: "x" * 51, voice: "Maya"},
      {language: "hr", voice: "x" * 51},
      {language: "hr", voice: "Maya", model: "x" * 51},
      {language: "hr", voice: "Maya", audio_format: "unknown"},
      {language: "hr", voice: "Maya", bitrate: 12_345},
      {language: "hr", voice: "Maya", speed: "fast"}
    ]

    invalid.each do |options|
      expect { connection.stream(**options) }.to raise_error(Soniox::ValidationError)
    end
    expect(connection.active_streams).to be_empty
  end

  it "covers TTS stream callbacks, validation, terminal controls, and audio enumeration" do
    factory = FakeRealtimeSocketFactory.new
    connection = Soniox::Realtime::TTS.new(client).connect(socket_factory: factory)
    stream = connection.stream(language: "hr", voice: "Maya", stream_id: "edge")
    received = []
    expect { stream.on(:audio) }.to raise_error(ArgumentError, /block/)
    stream.on(:audio) { |event| received << event.audio }

    expect { stream.write(nil) }.to raise_error(Soniox::ValidationError, /String/)
    expect { stream.write("x" * 5_001) }.to raise_error(Soniox::ValidationError, /5000/)
    factory.socket.deliver(stream_id: "edge", audio: Base64.strict_encode64("chunk"), audio_end: true)
    factory.socket.deliver(stream_id: "edge", terminated: true)
    expect(received).to eq(["chunk"])
    expect(stream.each_audio).to be_a(Enumerator)
    expect(stream.each_audio.to_a).to eq(["chunk"])
    expect { stream.write("late") }.to raise_error(Soniox::StateError)

    controls = connection.stream(language: "hr", voice: "Maya", stream_id: "controls")
    expect(controls.finish.finish.cancel.cancel).to equal(controls)
  end
end
