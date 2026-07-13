# frozen_string_literal: true

module Soniox
  module Realtime
    class TTS
      def initialize(client)
        @client = client
      end

      def connect(socket_factory: nil, keep_alive_interval: TTSConnection::KEEP_ALIVE_INTERVAL)
        TTSConnection.new(
          api_key: @client.api_key,
          url: endpoint(@client.tts_websocket_base_url, "/tts-websocket"),
          socket_factory: socket_factory,
          instrumenter: @client.method(:instrument),
          keep_alive_interval: keep_alive_interval
        ).connect
      end

      private

      def endpoint(base, path)
        value = base.to_s.sub(%r{/+\z}, "")
        value.end_with?(path) ? value : "#{value}#{path}"
      end
    end
  end
end
