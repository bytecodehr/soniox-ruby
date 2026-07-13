# frozen_string_literal: true

module Soniox
  module Realtime
    class STT
      def initialize(client)
        @client = client
      end

      def connect(socket_factory: nil, keep_alive_interval: STTSession::KEEP_ALIVE_INTERVAL, **config)
        STTSession.new(
          api_key: @client.api_key,
          url: endpoint(@client.websocket_base_url, "/transcribe-websocket"),
          config: config,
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
