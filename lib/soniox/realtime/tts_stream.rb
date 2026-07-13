# frozen_string_literal: true

module Soniox
  module Realtime
    class TTSStream
      attr_reader :stream_id, :state, :config

      def initialize(connection:, stream_id:, config:)
        @connection = connection
        @stream_id = stream_id
        @config = config.freeze
        @state = :open
        @events = EventQueue.new
        @callbacks = Hash.new { |hash, key| hash[key] = [] }
      end

      def write(text)
        raise Soniox::StateError, "stream is not accepting text" unless @state == :open
        raise Soniox::ValidationError, "text must be a String" unless text.is_a?(String)
        raise Soniox::ValidationError, "text exceeds 5000 characters" if text.length > 5_000
        return self if @connection.paused?

        @connection.send_stream_message(stream_id: stream_id, text: text, text_end: false)
        self
      end
      alias send_text write

      def finish(text = "")
        return self if %i[finishing terminated].include?(@state)
        raise Soniox::StateError, "stream cannot be finished from #{@state}" unless @state == :open
        return self if @connection.paused?

        @state = :finishing
        @connection.send_stream_message(stream_id: stream_id, text: text.to_s, text_end: true)
        self
      rescue StandardError
        @state = :open if @state == :finishing
        raise
      end

      def cancel
        return self if %i[cancelling terminated].include?(@state)
        raise Soniox::StateError, "stream cannot be cancelled from #{@state}" unless %i[open finishing].include?(@state)

        previous_state = @state
        @state = :cancelling
        @connection.send_stream_message(stream_id: stream_id, cancel: true)
        self
      rescue StandardError
        @state = previous_state if @state == :cancelling
        raise
      end

      def close = cancel
      def keep_alive = @connection.keep_alive
      alias keepalive keep_alive
      def pause = @connection.pause
      def resume = @connection.resume

      def on(type, &block)
        raise ArgumentError, "block required" unless block

        @callbacks[type.to_sym] << block
        self
      end

      def each_event(&block) = block ? @events.each(&block) : @events.each

      def each_audio
        return enum_for(__method__) unless block_given?

        each_event { |event| yield event.audio if event.audio? }
      end

      def next_event(timeout: nil) = @events.pop(timeout: timeout)
      def terminated? = @state == :terminated

      def receive(event)
        @events << event
        @callbacks[event.type].each { |callback| callback.call(event) }
        return unless event.finished? || event.error?

        @state = :terminated
        @events.close
      end

      def connection_failed(error)
        receive(Event.new(type: :error, stream_id: stream_id, error: error))
      end
    end
  end
end
