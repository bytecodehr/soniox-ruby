# frozen_string_literal: true

require_relative "keep_alive"
require_relative "token_buffer"

module Soniox
  module Realtime
    class STTSession < Session
      KEEP_ALIVE_INTERVAL = 5.0
      HEADER_AUDIO_FORMATS = %w[aac aiff amr asf flac mp3 ogg wav webm].freeze
      RAW_AUDIO_FORMATS = %w[
        pcm_s8 pcm_s16le pcm_s16be pcm_s24le pcm_s24be pcm_s32le pcm_s32be
        pcm_u8 pcm_u16le pcm_u16be pcm_u24le pcm_u24be pcm_u32le pcm_u32be
        pcm_f32le pcm_f32be pcm_f64le pcm_f64be mulaw alaw
      ].freeze
      AUDIO_FORMATS = (["auto"] + HEADER_AUDIO_FORMATS + RAW_AUDIO_FORMATS).freeze
      DEFAULTS = {
        model: "stt-rt-v5",
        audio_format: "mulaw",
        sample_rate: 8_000,
        num_channels: 1,
        enable_endpoint_detection: true
      }.freeze

      attr_reader :config, :token_buffer
      alias transcript token_buffer

      def final_text = token_buffer.final_text
      def non_final_text = token_buffer.non_final_text
      def text = token_buffer.text

      def initialize(api_key:, url:, config: {}, socket_factory: nil, instrumenter: nil,
                     keep_alive_interval: KEEP_ALIVE_INTERVAL)
        super(instrumenter: instrumenter)
        raise Soniox::ValidationError, "api_key is required" if api_key.to_s.empty?

        @api_key = api_key
        @url = url
        @config = DEFAULTS.merge(symbolize(config)).freeze
        @socket_factory = socket_factory || Socket::AsyncWebSocket.method(:connect)
        @keep_alive_interval = keep_alive_interval
        @token_buffer = TokenBuffer.new
        validate_config!
      end

      def connect
        transition!(to: :connecting, from: :initialized)
        instrument(:connect, provider: "stt", model: config[:model]) do
          @socket = @socket_factory.call(
            url: @url,
            on_message: method(:receive),
            on_close: method(:socket_closed),
            on_error: method(:socket_error)
          )
          @socket.send_text(JSON.generate(config.merge(api_key: @api_key)))
        end
        transition!(to: :open, from: :connecting)
        self
      rescue StandardError => error
        close_socket
        @state = :failed
        @events.close
        raise(error.is_a?(Soniox::RealtimeError) ? error : realtime_error({}, cause: error))
      end

      def push(audio)
        raise Soniox::StateError, "session is not accepting audio" unless %i[open paused].include?(@state)
        return false if @state == :paused
        raise Soniox::ValidationError, "audio must be a String" unless audio.is_a?(String)

        write_frame(:send_audio, byte_size: audio.bytesize) do
          @socket.send_binary(audio.b)
          true
        end
      end
      alias send_audio push

      def finalize
        ensure_control_state!
        write_frame(:finalize) { @socket.send_text(JSON.generate(type: "finalize")) }
        self
      end

      def keep_alive
        ensure_control_state!
        write_frame(:keep_alive) { @socket.send_text(JSON.generate(type: "keepalive")) }
        self
      end
      alias keepalive keep_alive

      def pause(finalize: true)
        ensure_control_state!
        return self if @state == :paused

        self.finalize if finalize
        transition!(to: :paused, from: :open)
        start_keep_alive
        self
      end

      def resume
        ensure_control_state!
        return self if @state == :open

        stop_keep_alive
        transition!(to: :open, from: :paused)
        self
      end

      def finish
        return self if %i[finishing finished closed].include?(@state)

        transition!(to: :finishing, from: %i[open paused])
        stop_keep_alive
        write_frame(:finish) { @socket.send_text("") }
        self
      end

      def close(timeout: 5)
        return self if @state == :closed

        error = nil
        begin
          finish if %i[open paused].include?(@state)
        rescue StandardError => caught
          error = caught.is_a?(Soniox::RealtimeError) ? caught : realtime_error({}, cause: caught)
          @state = :failed
        ensure
          stop_keep_alive
          close_socket(timeout: timeout)
          @state = :closed unless %i[finished failed].include?(@state)
          @events.close
        end
        raise error if error

        self
      end

      private

      def receive(payload)
        data = parse_json(payload)
        return receive_error(data) if data["error_code"]

        tokens = Array(data["tokens"])
        token_buffer.update(tokens)
        receive_tokens(data, tokens)
        receive_finished(data, tokens)
      rescue StandardError => e
        socket_error(e)
      end

      def receive_error(data)
        @state = :failed
        stop_keep_alive
        emit(Event.new(type: :error, error: realtime_error(data), raw: data))
        @events.close
      end

      def receive_tokens(data, tokens)
        unless tokens.empty?
          emit(Event.new(type: :result, tokens: tokens, raw: data,
                         final_audio_proc_ms: data["final_audio_proc_ms"],
                         total_audio_proc_ms: data["total_audio_proc_ms"]))
        end
        endpoint = tokens.any? { |token| token["text"] == "<end>" && token["is_final"] }
        emit(Event.new(type: :endpoint, tokens: tokens, raw: data)) if endpoint
      end

      def receive_finished(data, tokens)
        return unless data["finished"]

        @state = :finished
        stop_keep_alive
        emit(Event.new(type: :finished, tokens: tokens, raw: data))
        @events.close
      end

      def socket_error(error)
        return if closed?

        @state = :failed
        stop_keep_alive
        wrapped = error.is_a?(Soniox::RealtimeError) ? error : realtime_error({}, cause: error)
        emit(Event.new(type: :error, error: wrapped))
        @events.close
      end

      def socket_closed
        return if closed?

        @state = :closed
        stop_keep_alive
        @events.close
      end

      def ensure_control_state!
        raise Soniox::StateError, "session is not open" unless %i[open paused].include?(@state)
      end

      def validate_config!
        validate_present!(:model)
        validate_present!(:audio_format)
        format = config[:audio_format].to_s
        raise Soniox::ValidationError, "unsupported audio_format" unless AUDIO_FORMATS.include?(format)

        if RAW_AUDIO_FORMATS.include?(format)
          validate_positive!(:sample_rate)
          validate_positive!(:num_channels)
        end
        validate_range!(:max_endpoint_delay_ms, 500..3_000)
        validate_range!(:endpoint_sensitivity, -1.0..1.0)
        validate_range!(:endpoint_latency_adjustment_level, 0..3, integer: true)
        raise Soniox::ValidationError, "client_reference_id exceeds 256 characters" if config[:client_reference_id]&.to_s&.length.to_i > 256

        Array(config[:language_hints]).each do |language|
          raise Soniox::ValidationError, "language hints must be two-letter codes" unless language.to_s.length == 2
        end
      end

      def validate_range!(key, range, integer: false)
        value = config[key]
        return if value.nil?

        valid = value.is_a?(Numeric) && range.cover?(value) && (!integer || value.is_a?(Integer))
        raise Soniox::ValidationError, "#{key} is outside the supported range" unless valid
      end

      def validate_present!(key)
        raise Soniox::ValidationError, "#{key} is required" if config[key].to_s.empty?
      end

      def validate_positive!(key)
        raise Soniox::ValidationError, "#{key} must be positive" unless config[key].to_i.positive?
      end

      def symbolize(hash)
        hash.each_with_object({}) { |(key, value), result| result[key.to_sym] = value }
      end

      def start_keep_alive
        @keep_alive = KeepAlive.new(interval: @keep_alive_interval) { keep_alive }.start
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

      def write_frame(operation, metadata = {})
        instrument(operation, {provider: "stt"}.merge(metadata)) { yield }
      rescue Soniox::Error
        raise
      rescue StandardError => error
        raise realtime_error({}, cause: error)
      end
    end
  end
end
