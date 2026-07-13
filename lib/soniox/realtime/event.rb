# frozen_string_literal: true

module Soniox
  module Realtime
    # Immutable event yielded by realtime STT and TTS streams.
    class Event
      attr_reader :type, :tokens, :audio, :stream_id, :timestamps, :error, :raw,
                  :audio_end, :final_audio_proc_ms, :total_audio_proc_ms

      def initialize(type:, **attributes)
        @type = type.to_sym
        @tokens = immutable_tokens(attributes[:tokens])
        @audio = immutable_audio(attributes[:audio])
        @stream_id = deep_immutable(attributes[:stream_id])
        @timestamps = deep_immutable(attributes[:timestamps])
        @audio_end = attributes[:audio_end] == true
        @final_audio_proc_ms = attributes[:final_audio_proc_ms]
        @total_audio_proc_ms = attributes[:total_audio_proc_ms]
        @error = attributes[:error]
        @raw = deep_immutable(attributes.fetch(:raw, {}))
        freeze
      end

      def endpoint? = type == :endpoint
      def finished? = %i[finished terminated].include?(type)
      def audio? = type == :audio
      def error? = type == :error

      private

      def immutable_tokens(tokens)
        Array(tokens).map do |token|
          token.is_a?(Hash) ? deep_immutable(token.transform_keys(&:to_sym)) : deep_immutable(token)
        end.freeze
      end

      def immutable_audio(audio)
        audio&.dup&.freeze
      end

      def deep_immutable(value)
        case value
        when Hash
          value.each_with_object({}) { |(key, item), result| result[key] = deep_immutable(item) }.freeze
        when Array
          value.map { |item| deep_immutable(item) }.freeze
        when String
          value.dup.freeze
        else
          value&.freeze
        end
      end
    end
  end
end
