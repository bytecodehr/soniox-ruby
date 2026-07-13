# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"
require_relative "../support/fake_realtime_socket"

RSpec.describe Soniox::Realtime::STTSession do
  let(:factory) { FakeRealtimeSocketFactory.new }
  let(:client) { FakeRealtimeClient.new }
  let(:session) { Soniox::Realtime::STT.new(client).connect(socket_factory: factory) }

  it "connects with telephony-safe defaults without exposing the key to instrumentation" do
    session
    config = JSON.parse(factory.socket.text_frames.first)

    expect(config).to include(
      "api_key" => "test-secret-key",
      "model" => "stt-rt-v5",
      "audio_format" => "mulaw",
      "sample_rate" => 8_000,
      "num_channels" => 1
    )
    expect(client.events.to_s).not_to include("test-secret-key")
  end

  it "streams binary audio and supports local pause and resume" do
    expect(session.push("audio".b)).to be(true)
    session.pause
    expect(session.push("ignored".b)).to be(false)
    session.resume.push("more".b)

    expect(factory.socket.binary_frames).to eq(["audio".b, "more".b])
    expect(factory.socket.text_frames.drop(1).map { |frame| JSON.parse(frame) }).to include("type" => "finalize")
  end

  it "makes pause idempotent, finalizes by default, and permits opting out" do
    session.pause.pause.resume.resume

    controls = factory.socket.text_frames.drop(1).map { |frame| JSON.parse(frame) }
    expect(controls).to eq([{"type" => "finalize"}])

    second_factory = FakeRealtimeSocketFactory.new
    second = Soniox::Realtime::STT.new(client).connect(socket_factory: second_factory)
    second.pause(finalize: false).resume
    expect(second_factory.socket.text_frames.length).to eq(1)
  end

  it "sends periodic keepalive while paused and stops after resume" do
    local = Soniox::Realtime::STT.new(client).connect(socket_factory: factory, keep_alive_interval: 0.01)
    local.pause(finalize: false)
    Timeout.timeout(0.5) do
      sleep(0.005) until factory.socket.text_frames.any? { |frame| frame.include?("keepalive") }
    end
    local.resume
    count = factory.socket.text_frames.count { |frame| frame.include?("keepalive") }
    sleep(0.03)

    expect(factory.socket.text_frames.count { |frame| frame.include?("keepalive") }).to eq(count)
  end

  it "emits results, semantic endpoint, and completion events" do
    session
    factory.socket.deliver(tokens: [{text: "Bok", is_final: true}, {text: "<end>", is_final: true}])
    factory.socket.deliver(tokens: [], finished: true)

    expect(session.each_event.map(&:type)).to eq(%i[result endpoint finished])
    expect(session.state).to eq(:finished)
  end

  it "aggregates final tokens while replacing the non-final hypothesis" do
    session
    factory.socket.deliver(tokens: [{text: "Bok", is_final: false}])
    expect(session.text).to eq("Bok")
    expect(session.final_text).to eq("")

    factory.socket.deliver(tokens: [{text: "Bok ", is_final: true}, {text: "sv", is_final: false}])
    expect(session.final_text).to eq("Bok ")
    expect(session.non_final_text).to eq("sv")

    factory.socket.deliver(tokens: [{text: "svijete", is_final: true}, {text: "<end>", is_final: true}])
    expect(session.transcript.text).to eq("Bok svijete")
    expect(session.transcript.tokens).to all(be_frozen)
  end

  it "sends Soniox control frames and finishes only once" do
    session.finalize.keep_alive.finish.finish

    expect(factory.socket.text_frames.slice(1, 2).map { |frame| JSON.parse(frame) }).to eq([
                                                                                             {"type" => "finalize"},
                                                                                             {"type" => "keepalive"}
                                                                                           ])
    expect(factory.socket.text_frames.last).to eq("")
    expect(factory.socket.binary_frames).to be_empty
  end

  it "validates all raw audio formats and endpoint tuning ranges" do
    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {audio_format: "pcm_s16le", sample_rate: nil, num_channels: nil})
    end.to raise_error(Soniox::ValidationError, /sample_rate/)

    expect do
      Soniox::Realtime::STTSession.new(api_key: "key", url: "wss://example.test",
                                       config: {endpoint_sensitivity: 1.1})
    end.to raise_error(Soniox::ValidationError, /endpoint_sensitivity/)
  end

  it "maps provider errors and closes the event stream" do
    session
    factory.socket.deliver(error_code: 429, error_type: "limit_exceeded", error_message: "busy", request_id: "req-1")
    event = session.next_event(timeout: 0.1)

    expect(event.type).to eq(:error)
    expect(event.error).to be_a(Soniox::RealtimeError)
    expect(event.error.status).to eq(429)
    expect(session.state).to eq(:failed)
  end

  it "closes the socket when sending initial configuration fails" do
    socket = nil
    failing_factory = lambda do |**options|
      socket = FakeRealtimeSocket.new(**options)
      allow(socket).to receive(:send_text).and_raise(IOError, "write failed")
      socket
    end

    expect do
      described_class.new(api_key: "key", url: "wss://example.test", socket_factory: failing_factory).connect
    end.to raise_error(Soniox::RealtimeError, /write failed/)
    expect(socket).to be_closed
  end

  it "still closes within the socket contract when finish signaling fails" do
    local = session
    allow(factory.socket).to receive(:send_text).and_raise(IOError, "write failed")

    expect { local.close(timeout: 0.01) }.to raise_error(Soniox::RealtimeError, /write failed/)
    expect(factory.socket).to be_closed
    expect(local.state).to eq(:failed)
  end
end
