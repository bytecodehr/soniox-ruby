# frozen_string_literal: true

require "base64"
require "securerandom"
require_relative "keep_alive"

module Soniox
  module Realtime
    class TTSConnection < Session
      MAX_STREAMS = 5
      KEEP_ALIVE_INTERVAL = 25.0
      AUDIO_FORMATS = %w[pcm_f32le pcm_s16le pcm_mulaw pcm_alaw wav aac mp3 opus flac].freeze
      SAMPLE_RATES = [8_000, 16_000, 24_000, 44_100, 48_000].freeze
      BITRATES = [32_000, 64_000, 96_000, 128_000, 192_000, 256_000, 320_000].freeze
      DEFAULTS = {
        model: "tts-rt-v1",
        audio_format: "pcm_mulaw",
        sample_rate: 8_000
      }.freeze

      def initialize(api_key:, url:, socket_factory: nil, instrumenter: nil,
                     keep_alive_interval: KEEP_ALIVE_INTERVAL)
        super(instrumenter: instrumenter)
        raise Soniox::ValidationError, "api_key is required" if api_key.to_s.empty?

        @api_key = api_key
        @url = url
        @socket_factory = socket_factory || Socket::AsyncWebSocket.method(:connect)
        @keep_alive_interval = keep_alive_interval
        @paused = false
        @streams = {}
        @streams_mutex = Mutex.new
      end

      def connect
        transition!(to: :connecting, from: :initialized)
        @socket = instrument(:connect, provider: "tts") do
          @socket_factory.call(
            url: @url,
            on_message: method(:receive),
            on_close: method(:socket_closed),
            on_error: method(:socket_error)
          )
        end
        transition!(to: :open, from: :connecting)
        self
      rescue StandardError
        @state = :failed
        raise
      end

      def stream(language:, voice:, stream_id: nil, **options)
        registered = false
        ensure_connection_open!
        validate_required!(:language, language)
        validate_required!(:voice, voice)
        config = build_stream_config(language, voice, stream_id, options)
        validate_stream_config!(config)

        result = register_stream(config)
        registered = true
        send_json(config.merge(api_key: @api_key), operation: :start_stream,
                                                   stream_id: config[:stream_id], model: config[:model])
        result
      rescue StandardError
        unregister_stream(config[:stream_id]) if registered
        raise
      end

      def keep_alive
        raise Soniox::StateError, "connection is not open" unless @state == :open

        send_json({keep_alive: true}, operation: :keep_alive)
        self
      end
      alias keepalive keep_alive

      def paused? = @paused
      alias paused paused?

      def pause
        ensure_connection_open!
        return self if paused?

        @paused = true
        @keep_alive = KeepAlive.new(interval: @keep_alive_interval) { keep_alive }.start
        self
      end

      def resume
        ensure_connection_open!
        return self unless paused?

        stop_keep_alive
        @paused = false
        self
      end

      def send_stream_message(payload)
        return false if paused? && payload.key?(:text)

        send_json(payload, operation: :stream_input, stream_id: payload[:stream_id])
      end

      def active_streams
        @streams_mutex.synchronize { @streams.values.dup.freeze }
      end

      def close(timeout: 5)
        return self if @state == :closed

        @state = :closed
        @paused = false
        stop_keep_alive
        error = Soniox::RealtimeError.new("Realtime TTS connection closed")
        callback_error = nil
        begin
          detach_streams.each do |stream|
            stream.connection_failed(error)
          rescue StandardError => caught
            callback_error ||= caught
          end
        ensure
          close_socket(timeout: timeout)
          @events.close
        end
        raise callback_error if callback_error

        self
      end

      private

      def send_json(payload, operation:, **metadata)
        instrument(operation, {provider: "tts"}.merge(metadata)) { @socket.send_text(JSON.generate(payload)) }
      rescue Soniox::Error
        raise
      rescue StandardError => error
        raise realtime_error({}, cause: error)
      end

      def receive(payload)
        data = parse_json(payload)
        stream = @streams_mutex.synchronize { @streams[data["stream_id"]] }
        return receive_stream_error(data, stream) if data["error_code"]

        return if data.key?("audio") && !receive_audio(data, stream)

        receive_termination(data, stream) if data["terminated"]
      rescue StandardError => e
        socket_error(e)
      end

      def receive_stream_error(data, stream)
        event = Event.new(type: :error, stream_id: data["stream_id"], error: realtime_error(data), raw: data)
        if stream
          stream.receive(event)
          unregister_stream(data["stream_id"])
        else
          emit(event)
        end
      end

      def receive_audio(data, stream)
        event = Event.new(type: :audio, audio: Base64.strict_decode64(data["audio"]),
                          stream_id: data["stream_id"], timestamps: data["timestamps"], raw: data,
                          audio_end: data["audio_end"])
        stream&.receive(event)
        true
      rescue ArgumentError => error
        wrapped = Soniox::RealtimeError.new("Invalid realtime TTS audio payload",
                                            details: {cause: error.class.name})
        event = Event.new(type: :error, stream_id: data["stream_id"], error: wrapped, raw: data)
        if stream
          stream.receive(event)
          unregister_stream(data["stream_id"])
        else
          emit(event)
        end
        false
      end

      def receive_termination(data, stream)
        stream&.receive(Event.new(type: :terminated, stream_id: data["stream_id"], raw: data))
        unregister_stream(data["stream_id"])
      end

      def socket_error(error)
        return if closed?

        @state = :failed
        @paused = false
        stop_keep_alive
        wrapped = error.is_a?(Soniox::RealtimeError) ? error : realtime_error({}, cause: error)
        detach_streams.each { |stream| stream.connection_failed(wrapped) }
        emit(Event.new(type: :error, error: wrapped))
        @events.close
      end

      def socket_closed
        return if closed?

        @state = :closed
        @paused = false
        stop_keep_alive
        error = Soniox::RealtimeError.new("Realtime TTS connection closed")
        detach_streams.each { |stream| stream.connection_failed(error) }
        @events.close
      end

      def validate_stream_config!(config)
        validate_required!(:stream_id, config[:stream_id])
        validate_required!(:model, config[:model])
        validate_required!(:audio_format, config[:audio_format])
        validate_max_length!(:stream_id, config[:stream_id], 256)
        %i[model language voice].each { |name| validate_max_length!(name, config[name], 50) }
        raise Soniox::ValidationError, "unsupported audio_format" unless AUDIO_FORMATS.include?(config[:audio_format].to_s)

        validate_choice!(:sample_rate, config[:sample_rate], SAMPLE_RATES)
        validate_choice!(:bitrate, config[:bitrate], BITRATES)
        validate_speed!(config[:speed])
      end

      def ensure_connection_open!
        raise Soniox::StateError, "connection is not open" unless @state == :open
      end

      def validate_required!(name, value)
        raise Soniox::ValidationError, "#{name} is required" if value.to_s.empty?
      end

      def validate_max_length!(name, value, maximum)
        raise Soniox::ValidationError, "#{name} exceeds #{maximum} characters" if value.to_s.length > maximum
      end

      def validate_choice!(name, value, choices)
        return if value.nil? || choices.include?(value)

        raise Soniox::ValidationError, "unsupported #{name}"
      end

      def validate_speed!(speed)
        return if speed.nil? || (speed.is_a?(Numeric) && (0.7..1.3).cover?(speed))

        raise Soniox::ValidationError, "speed must be between 0.7 and 1.3"
      end

      def build_stream_config(language, voice, stream_id, options)
        id = stream_id || "tts-#{SecureRandom.uuid}"
        DEFAULTS.merge(options).merge(language: language, voice: voice, stream_id: id)
      end

      def register_stream(config)
        @streams_mutex.synchronize do
          if @streams.length >= MAX_STREAMS
            raise Soniox::StateError,
                  "at most #{MAX_STREAMS} active streams are allowed"
          end
          raise Soniox::StateError, "stream_id is already active" if @streams.key?(config[:stream_id])

          @streams[config[:stream_id]] = TTSStream.new(connection: self, stream_id: config[:stream_id], config: config)
        end
      end

      def unregister_stream(stream_id)
        @streams_mutex.synchronize { @streams.delete(stream_id) }
      end

      def detach_streams
        @streams_mutex.synchronize do
          streams = @streams.values
          @streams = {}
          streams
        end
      end

      def stop_keep_alive
        @keep_alive&.stop
        @keep_alive = nil
      end

      def close_socket(timeout: 5)
        @socket&.close(timeout: timeout)
      rescue StandardError
        false
      end
    end
  end
end
