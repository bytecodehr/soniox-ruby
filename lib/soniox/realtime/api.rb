# frozen_string_literal: true

require_relative "event"
require_relative "event_queue"
require_relative "session"
require_relative "socket/async_websocket"
require_relative "stt_session"
require_relative "stt"
require_relative "tts_stream"
require_relative "tts_connection"
require_relative "tts"

module Soniox
  module Realtime
    class API
      def initialize(client)
        @client = client
      end

      def stt = (@stt ||= STT.new(@client))
      def tts = (@tts ||= TTS.new(@client))
    end
  end
end
