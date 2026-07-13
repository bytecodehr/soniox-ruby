# frozen_string_literal: true

class FakeRealtimeSocket
  attr_reader :url, :text_frames, :binary_frames

  def initialize(url:, on_message:, on_close:, on_error:)
    @url = url
    @on_message = on_message
    @on_close = on_close
    @on_error = on_error
    @text_frames = []
    @binary_frames = []
    @closed = false
  end

  def send_text(payload)
    raise IOError, "closed" if @closed

    @text_frames << payload
    payload.bytesize
  end

  def send_binary(payload)
    raise IOError, "closed" if @closed

    @binary_frames << payload
    payload.bytesize
  end

  def deliver(payload)
    @on_message.call(payload.is_a?(String) ? payload : JSON.generate(payload))
  end

  def fail_with(error)
    @on_error.call(error)
  end

  def close(**)
    @closed = true
    @on_close.call
    self
  end

  def closed? = @closed
end

class FakeRealtimeSocketFactory
  attr_reader :sockets

  def initialize
    @sockets = []
  end

  def call(**options)
    FakeRealtimeSocket.new(**options).tap { |socket| @sockets << socket }
  end

  def socket = sockets.fetch(0)
end

class FakeRealtimeClient
  attr_reader :api_key, :websocket_base_url, :tts_websocket_base_url, :events

  def initialize
    @api_key = "test-secret-key"
    @websocket_base_url = "wss://stt.example.test/transcribe-websocket"
    @tts_websocket_base_url = "wss://tts.example.test/tts-websocket"
    @events = []
  end

  def instrument(name, payload = {})
    events << [name, payload]
    block_given? ? yield : nil
  end
end
