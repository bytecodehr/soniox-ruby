# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"

RSpec.describe "Soniox realtime validation and failure branches" do
  let(:client) { FakeRealtimeClient.new }

  it "validates the complete realtime STT configuration surface" do
    base = {api_key: "key", url: "wss://offline.test"}
    invalid_configs = [
      [{model: ""}, /model/],
      [{audio_format: "unknown"}, /audio_format/],
      [{audio_format: "pcm_s16le", sample_rate: 0}, /sample_rate/],
      [{audio_format: "pcm_s16le", num_channels: 0}, /num_channels/],
      [{max_endpoint_delay_ms: 499}, /max_endpoint_delay_ms/],
      [{endpoint_sensitivity: "high"}, /endpoint_sensitivity/],
      [{endpoint_latency_adjustment_level: 1.5}, /endpoint_latency_adjustment_level/],
      [{client_reference_id: "x" * 257}, /client_reference_id/],
      [{language_hints: ["cro"]}, /language hints/]
    ]

    expect do
      Soniox::Realtime::STTSession.new(api_key: "", url: "wss://offline.test")
    end.to raise_error(Soniox::ValidationError, /api_key/)
    invalid_configs.each do |config, message|
      expect do
        Soniox::Realtime::STTSession.new(**base, config: config)
      end.to raise_error(Soniox::ValidationError, message)
    end

    header_audio = Soniox::Realtime::STTSession.new(
      **base, config: {audio_format: "wav", sample_rate: nil, num_channels: nil}
    )
    expect(header_audio.config[:audio_format]).to eq("wav")
  end

  it "bounds STT startup, control, close, and socket failures" do
    session = Soniox::Realtime::STTSession.new(
      api_key: "key", url: "wss://offline.test", socket_factory: FakeRealtimeSocketFactory.new
    )
    expect { session.push("audio") }.to raise_error(Soniox::StateError)
    expect { session.finalize }.to raise_error(Soniox::StateError)

    failing_factory = lambda do |**|
      raise IOError, "connect failed"
    end
    failed = Soniox::Realtime::STTSession.new(
      api_key: "key", url: "wss://offline.test", socket_factory: failing_factory
    )
    expect { failed.connect }.to raise_error(Soniox::RealtimeError, /connect failed/)
    expect(failed.state).to eq(:failed)

    factory = FakeRealtimeSocketFactory.new
    open_session = Soniox::Realtime::STT.new(client).connect(socket_factory: factory)
    expect { open_session.push(123) }.to raise_error(Soniox::ValidationError, /String/)
    factory.socket.fail_with(IOError.new("read failed"))
    expect(open_session.next_event(timeout: 0.1)).to be_error
    expect(open_session.close.close).to equal(open_session)

    close_factory = lambda do |**options|
      Class.new(FakeRealtimeSocket) do
        def send_text(payload)
          raise IOError, "finish failed" if payload.empty?

          super
        end
      end.new(**options)
    end
    close_session = Soniox::Realtime::STT.new(client).connect(socket_factory: close_factory)
    expect { close_session.close }.to raise_error(Soniox::RealtimeError, /finish failed/)
    expect(close_session.state).to eq(:failed)
  end

  it "validates TTS connection and stream settings without losing duplicate streams" do
    expect do
      Soniox::Realtime::TTSConnection.new(api_key: "", url: "wss://offline.test")
    end.to raise_error(Soniox::ValidationError, /api_key/)

    disconnected = Soniox::Realtime::TTSConnection.new(api_key: "key", url: "wss://offline.test")
    expect { disconnected.stream(language: "hr", voice: "voice") }.to raise_error(Soniox::StateError)

    factory = FakeRealtimeSocketFactory.new
    connection = Soniox::Realtime::TTS.new(client).connect(socket_factory: factory)
    invalid_options = [
      [{language: "", voice: "voice"}, /language/],
      [{language: "hr", voice: ""}, /voice/],
      [{language: "hr", voice: "voice", stream_id: ""}, /stream_id/],
      [{language: "hr", voice: "voice", model: ""}, /model/],
      [{language: "hr", voice: "voice", audio_format: "unknown"}, /audio_format/],
      [{language: "hr", voice: "voice", bitrate: 12_345}, /bitrate/],
      [{language: "hr", voice: "voice", speed: "fast"}, /speed/],
      [{language: "hr", voice: "v" * 51}, /voice exceeds/],
      [{language: "hr", voice: "voice", stream_id: "s" * 257}, /stream_id exceeds/]
    ]
    invalid_options.each do |options, message|
      expect { connection.stream(**options) }.to raise_error(Soniox::ValidationError, message)
    end

    original = connection.stream(language: "hr", voice: "voice", stream_id: "same")
    expect do
      connection.stream(language: "hr", voice: "voice", stream_id: "same")
    end.to raise_error(Soniox::StateError, /already active/)
    expect(connection.active_streams).to include(original)

    connection.pause.pause.resume.resume
    connection.close.close
    expect { connection.keep_alive }.to raise_error(Soniox::StateError)
  end

  it "isolates unknown TTS events and exercises terminal stream behavior" do
    factory = FakeRealtimeSocketFactory.new
    connection = Soniox::Realtime::TTS.new(client).connect(socket_factory: factory)
    stream = connection.stream(language: "hr", voice: "voice", stream_id: "stream")

    expect { stream.on(:audio) }.to raise_error(ArgumentError, /block/)
    expect { stream.write(123) }.to raise_error(Soniox::ValidationError, /String/)
    expect { stream.write("x" * 5001) }.to raise_error(Soniox::ValidationError, /5000/)
    expect(stream.each_audio).to be_a(Enumerator)

    received = []
    stream.on(:audio) { |event| received << event.audio }
    factory.socket.deliver(stream_id: "stream", audio: Base64.strict_encode64("sound"))
    expect(received).to eq(["sound"])

    stream.finish.finish
    expect { stream.write("late") }.to raise_error(Soniox::StateError)
    stream.cancel.cancel
    expect { stream.finish }.to raise_error(Soniox::StateError)

    factory.socket.deliver(stream_id: "unknown", error_code: 400, error_message: "unknown")
    expect(connection.next_event(timeout: 0.1)).to be_error
    factory.socket.deliver(stream_id: "unknown", audio: "invalid base64")
    expect(connection.next_event(timeout: 0.1)).to be_error

    factory.socket.fail_with(IOError.new("socket failed"))
    expect(connection.state).to eq(:failed)
    expect(stream).to be_terminated
    expect(stream.close).to equal(stream)
  end
end
