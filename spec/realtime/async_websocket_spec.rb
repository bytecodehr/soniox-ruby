# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"

RSpec.describe Soniox::Realtime::Socket::AsyncWebSocket do
  let(:connection) do
    Class.new do
      attr_reader :messages

      def initialize = (@messages = [])
      def write(message) = messages << message
      def flush = nil
    end.new
  end

  let(:socket) do
    described_class.new(url: "wss://example.test", on_message: ->(_message) {},
                        on_close: -> {}, on_error: ->(_error) {}).tap do |instance|
      instance.instance_variable_set(:@connection, connection)
    end
  end

  it "writes exact text JSON without double encoding it" do
    require "protocol/websocket/message"

    socket.send_text('{"type":"keepalive"}')

    expect(connection.messages.first).to be_a(Protocol::WebSocket::TextMessage)
    expect(connection.messages.first.to_str).to eq('{"type":"keepalive"}')
  end

  it "preserves binary audio bytes" do
    require "protocol/websocket/message"

    socket.send_binary("\x00\xFF".b)

    expect(connection.messages.first).to be_a(Protocol::WebSocket::BinaryMessage)
    expect(connection.messages.first.to_str).to eq("\x00\xFF".b)
  end

  it "rejects writes after close and reports the error" do
    errors = []
    instance = described_class.new(
      url: "wss://offline.test",
      on_message: ->(_message) {},
      on_close: -> {},
      on_error: ->(error) { errors << error }
    )

    expect(instance.close).to be(true)
    expect(instance.close).to be(false)
    expect { instance.send_text("late") }.to raise_error(IOError, /closed/)
    expect(errors.last).to be_a(IOError)
  end

  it "serializes concurrent writers and reports connection failures" do
    failing_connection = Class.new do
      def write(_message) = raise(IOError, "write failed")
      def flush = nil
    end.new
    errors = []
    instance = described_class.new(
      url: "wss://offline.test",
      on_message: ->(_message) {},
      on_close: -> {},
      on_error: ->(error) { errors << error }
    )
    instance.instance_variable_set(:@connection, failing_connection)

    expect { instance.send_binary("audio") }.to raise_error(IOError, /write failed/)
    expect(errors.last.message).to eq("write failed")
  end

  it "routes text-like and generic messages and always closes the reader" do
    text_like = Struct.new(:value) { def to_str = value }.new("text-like")
    generic = Object.new
    def generic.to_s = "generic"
    messages = []
    closes = 0
    reads = [text_like, generic, nil]
    reading_connection = Object.new
    reading_connection.define_singleton_method(:read) { reads.shift }
    instance = described_class.new(
      url: "wss://offline.test",
      on_message: ->(message) { messages << message },
      on_close: -> { closes += 1 },
      on_error: ->(_error) { raise "unexpected error" }
    )
    instance.instance_variable_set(:@connection, reading_connection)

    instance.send(:read_loop)

    expect(messages).to eq(%w[text-like generic])
    expect(closes).to eq(1)
  end

  it "reports reader errors unless already closing" do
    errors = []
    closes = 0
    failing_connection = Object.new
    failing_connection.define_singleton_method(:read) { raise IOError, "read failed" }
    instance = described_class.new(
      url: "wss://offline.test",
      on_message: ->(_message) {},
      on_close: -> { closes += 1 },
      on_error: ->(error) { errors << error }
    )
    instance.instance_variable_set(:@connection, failing_connection)
    instance.send(:read_loop)
    expect(errors.map(&:message)).to eq(["read failed"])

    instance.instance_variable_set(:@closed, true)
    instance.send(:read_loop)
    expect(errors.length).to eq(1)
    expect(closes).to eq(2)
  end

  it "closes the underlying connection and bounded reader" do
    connection = instance_double("WebSocketConnection")
    reader = instance_double(Thread)
    expect(connection).to receive(:close)
    expect(reader).to receive(:join).with(0.25)
    instance = described_class.new(
      url: "wss://offline.test",
      on_message: ->(_message) {},
      on_close: -> {},
      on_error: ->(_error) {}
    )
    instance.instance_variable_set(:@connection, connection)
    instance.instance_variable_set(:@reader, reader)

    expect(instance.close(timeout: 0.25)).to be(true)
  end

  it "reports close failures without raising" do
    connection = Object.new
    connection.define_singleton_method(:close) { raise IOError, "close failed" }
    errors = []
    instance = described_class.new(
      url: "wss://offline.test",
      on_message: ->(_message) {},
      on_close: -> {},
      on_error: ->(error) { errors << error }
    )
    instance.instance_variable_set(:@connection, connection)

    expect(instance.close).to be(false)
    expect(errors.last.message).to eq("close failed")
  end

  it "connects through async-websocket without opening anything during initialization" do
    require "async/http/endpoint"
    require "async/websocket/client"

    endpoint = instance_double(Async::HTTP::Endpoint)
    connection = Object.new
    connection.define_singleton_method(:read) { nil }
    connection.define_singleton_method(:close) { true }
    allow(Async::HTTP::Endpoint).to receive(:parse).with(
      "wss://offline.test",
      alpn_protocols: Async::HTTP::Protocol::HTTP11.names
    ).and_return(endpoint)
    allow(Async::WebSocket::Client).to receive(:connect).with(endpoint).and_return(connection)
    closes = Queue.new

    instance = described_class.connect(
      url: "wss://offline.test",
      on_message: ->(_message) {},
      on_close: -> { closes << true },
      on_error: ->(error) { raise error }
    )

    expect(instance).to be_a(described_class)
    expect(Timeout.timeout(1) { closes.pop }).to be(true)
    instance.close
  end

  it "reports connection setup failures" do
    require "async/http/endpoint"
    require "async/websocket/client"

    allow(Async::HTTP::Endpoint).to receive(:parse).and_raise(URI::InvalidURIError, "invalid")
    errors = []
    instance = described_class.new(
      url: "not-a-websocket",
      on_message: ->(_message) {},
      on_close: -> {},
      on_error: ->(error) { errors << error }
    )

    expect { instance.connect }.to raise_error(URI::InvalidURIError)
    expect(errors.last).to be_a(URI::InvalidURIError)
  end
end
