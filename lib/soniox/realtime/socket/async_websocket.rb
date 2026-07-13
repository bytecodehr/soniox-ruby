# frozen_string_literal: true

require "protocol/websocket/message"

module Soniox
  module Realtime
    module Socket
      # Thin async-websocket adapter. Tests and applications can inject any
      # factory with the same keyword contract; no connection is opened at load.
      class AsyncWebSocket
        def self.connect(**)
          new(**).tap(&:connect)
        end

        def initialize(url:, on_message:, on_close:, on_error:)
          @url = url
          @on_message = on_message
          @on_close = on_close
          @on_error = on_error
          @write_mutex = Mutex.new
          @closed = false
        end

        def connect
          require "async/http/endpoint"
          require "async/websocket/client"
          require "protocol/websocket/message"

          # Soniox advertises HTTP/2 through ALPN, but its WebSocket endpoint
          # expects an HTTP/1.1 upgrade rather than RFC 8441 extended CONNECT.
          endpoint = Async::HTTP::Endpoint.parse(
            @url,
            alpn_protocols: Async::HTTP::Protocol::HTTP11.names
          )
          ready = Queue.new
          @reader = Thread.new { connect_and_read(endpoint, ready) }
          result = ready.pop
          raise result if result.is_a?(Exception)

          self
        rescue StandardError => e
          @on_error.call(e)
          raise
        end

        def send_text(payload)
          write(Protocol::WebSocket::TextMessage.new(payload.to_s))
        end

        def send_binary(payload)
          write(Protocol::WebSocket::BinaryMessage.new(payload.to_s.b))
        end

        def close(timeout: 5)
          return false if @closed

          @closed = true
          @connection&.close
          @reader&.join(timeout)
          true
        rescue StandardError => e
          @on_error.call(e)
          false
        end

        private

        def connect_and_read(endpoint, ready)
          connected = false
          Async::WebSocket::Client.connect(endpoint) do |connection|
            @connection = connection
            ready << true
            connected = true
            read_loop
          end
        rescue StandardError => e
          if connected
            @on_error.call(e) unless @closed
          else
            ready << e
          end
        end

        def write(message)
          raise IOError, "WebSocket is closed" if @closed

          @write_mutex.synchronize do
            @connection.write(message)
            @connection.flush
          end
          true
        rescue StandardError => e
          @on_error.call(e)
          raise
        end

        def read_loop
          while (message = @connection.read)
            @on_message.call(message.respond_to?(:to_str) ? message.to_str : message.to_s)
          end
        rescue StandardError => e
          @on_error.call(e) unless @closed
        ensure
          @on_close.call
        end
      end
    end
  end
end
