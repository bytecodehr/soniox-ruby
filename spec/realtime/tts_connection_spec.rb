# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"
require_relative "../support/fake_realtime_socket"

RSpec.describe Soniox::Realtime::TTSConnection do
  let(:factory) { FakeRealtimeSocketFactory.new }
  let(:client) { FakeRealtimeClient.new }
  let(:connection) { Soniox::Realtime::TTS.new(client).connect(socket_factory: factory) }

  it "starts a μ-law stream and decodes audio" do
    stream = connection.stream(language: "hr", voice: "Matilda", stream_id: "one")
    config = JSON.parse(factory.socket.text_frames.first)

    expect(config).to include(
      "api_key" => "test-secret-key",
      "model" => "tts-rt-v1",
      "audio_format" => "pcm_mulaw",
      "sample_rate" => 8_000,
      "language" => "hr",
      "voice" => "Matilda",
      "stream_id" => "one"
    )

    factory.socket.deliver(stream_id: "one", audio: Base64.strict_encode64("sound"), audio_end: false)
    stream.finish
    factory.socket.deliver(stream_id: "one", terminated: true)

    events = stream.each_event.to_a
    expect(events.map(&:type)).to eq(%i[audio terminated])
    expect(events.first.audio).to eq("sound")
  end

  it "multiplexes five streams and rejects a sixth" do
    5.times { |index| connection.stream(language: "hr", voice: "Maya", stream_id: "s#{index}") }

    expect do
      connection.stream(language: "hr", voice: "Maya", stream_id: "too-many")
    end.to raise_error(Soniox::StateError, /at most 5/)
  end

  it "does not unregister an existing stream when a duplicate ID is rejected" do
    existing = connection.stream(language: "hr", voice: "Maya", stream_id: "same")

    expect do
      connection.stream(language: "hr", voice: "Maya", stream_id: "same")
    end.to raise_error(Soniox::StateError, /already active/)

    expect(connection.active_streams).to eq([existing])
    factory.socket.deliver(stream_id: "same", audio: Base64.strict_encode64("still active"))
    expect(existing.next_event(timeout: 0.1).audio).to eq("still active")
  end

  it "unregisters only the newly registered stream when sending its config fails" do
    existing = connection.stream(language: "hr", voice: "Maya", stream_id: "existing")
    allow(factory.socket).to receive(:send_text).and_raise(IOError, "write failed")

    expect do
      connection.stream(language: "hr", voice: "Maya", stream_id: "new")
    end.to raise_error(Soniox::RealtimeError, /write failed/)
    expect(connection.active_streams).to eq([existing])
  end

  it "restores stream state when finish or cancel cannot be sent" do
    stream = connection.stream(language: "hr", voice: "Maya", stream_id: "retryable")
    allow(factory.socket).to receive(:send_text).and_raise(IOError, "write failed")

    expect { stream.finish }.to raise_error(Soniox::RealtimeError, /write failed/)
    expect(stream.state).to eq(:open)
    expect { stream.cancel }.to raise_error(Soniox::RealtimeError, /write failed/)
    expect(stream.state).to eq(:open)
  end

  it "keeps stream errors isolated" do
    first = connection.stream(language: "hr", voice: "Maya", stream_id: "first")
    second = connection.stream(language: "hr", voice: "Maya", stream_id: "second")
    factory.socket.deliver(stream_id: "first", error_code: 400, error_type: "invalid_request", error_message: "bad")

    expect(first.next_event(timeout: 0.1).type).to eq(:error)
    expect(first.state).to eq(:terminated)
    expect(second.state).to eq(:open)
    expect(connection.state).to eq(:open)
    expect(connection.active_streams).to eq([second])
  end

  it "releases a multiplex slot after a stream-level error" do
    streams = 5.times.map { |index| connection.stream(language: "hr", voice: "Maya", stream_id: "s#{index}") }
    factory.socket.deliver(stream_id: "s0", error_code: 400, error_message: "bad")

    replacement = connection.stream(language: "hr", voice: "Maya", stream_id: "replacement")
    expect(streams.first.state).to eq(:terminated)
    expect(connection.active_streams).to include(replacement)
  end

  it "isolates malformed base64 audio to its stream and releases the slot" do
    first = connection.stream(language: "hr", voice: "Maya", stream_id: "first")
    second = connection.stream(language: "hr", voice: "Maya", stream_id: "second")
    factory.socket.deliver(stream_id: "first", audio: "not base64!")

    event = first.next_event(timeout: 0.1)
    expect(event).to be_error
    expect(event.error.message).to match(/Invalid realtime TTS audio/)
    expect(first).to be_terminated
    expect(second.state).to eq(:open)
    expect(connection.state).to eq(:open)
    expect(connection.active_streams).to eq([second])
  end

  it "supports cancellation and connection keepalive" do
    stream = connection.stream(language: "hr", voice: "Maya", stream_id: "cancel-me")
    stream.write("Pozdrav").cancel.cancel
    connection.keep_alive

    frames = factory.socket.text_frames.map { |frame| JSON.parse(frame) }
    expect(frames).to include(
      {"stream_id" => "cancel-me", "text" => "Pozdrav", "text_end" => false},
      {"stream_id" => "cancel-me", "cancel" => true},
      {"keep_alive" => true}
    )
  end

  it "supports stream keepalive and pauses text without suppressing cancel" do
    stream = connection.stream(language: "hr", voice: "Maya", stream_id: "paused")
    stream.pause
    stream.write("ignored").finish
    stream.cancel
    stream.keep_alive
    stream.resume

    frames = factory.socket.text_frames.map { |frame| JSON.parse(frame) }
    expect(frames).not_to include("stream_id" => "paused", "text" => "ignored", "text_end" => false)
    expect(frames).to include({"stream_id" => "paused", "cancel" => true}, {"keep_alive" => true})
  end

  it "sends periodic keepalive while the multiplexed connection is paused" do
    local = Soniox::Realtime::TTS.new(client).connect(socket_factory: factory, keep_alive_interval: 0.01)
    local.pause
    Timeout.timeout(0.5) do
      sleep(0.005) until factory.socket.text_frames.any? { |frame| frame.include?("keep_alive") }
    end
    local.resume
    count = factory.socket.text_frames.count { |frame| frame.include?("keep_alive") }
    sleep(0.03)

    expect(factory.socket.text_frames.count { |frame| frame.include?("keep_alive") }).to eq(count)
  end

  it "rejects unsupported realtime TTS output settings" do
    expect do
      connection.stream(language: "hr", voice: "Maya", stream_id: "bad", sample_rate: 12_345)
    end.to raise_error(Soniox::ValidationError, /sample_rate/)
  end
end
