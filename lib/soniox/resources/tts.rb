# frozen_string_literal: true

module Soniox
  module Resources
    class TTS < Base
      DEFAULT_MODEL = "tts-rt-v1"
      DEFAULT_VOICE = "Adrian"
      AUDIO_FORMATS = %w[pcm_f32le pcm_s16le pcm_mulaw pcm_alaw wav aac mp3 opus flac].freeze
      SAMPLE_RATES = [8000, 16_000, 24_000, 44_100, 48_000].freeze
      BITRATES = [32_000, 64_000, 96_000, 128_000, 192_000, 256_000, 320_000].freeze

      # Keep the supported wire options explicit at this public boundary.
      # rubocop:disable Metrics/ParameterLists
      def stream(text:, voice:, model: DEFAULT_MODEL, language: "en", config: nil,
                 audio_format: nil, sample_rate: nil, bitrate: nil, retry_policy: nil)
        payload = tts_payload(text: text, voice: voice, model: model, language: language,
                              config: config, audio_format: audio_format, sample_rate: sample_rate, bitrate: bitrate)
        response = request_post("/tts", json: payload, type: nil, base: :tts, retry_policy: retry_policy, stream: true)
        response.each_chunk
      end
      # rubocop:enable Metrics/ParameterLists

      def generate(**options)
        stream(**options).to_a.join.b
      end

      def generate_to_file(output, voice: DEFAULT_VOICE, **options)
        io, close_after = output_io(output)
        bytes = 0
        stream(voice: voice, **options).each { |chunk| bytes += io.write(chunk) }
        bytes
      ensure
        io&.close if close_after
      end

      private

      def tts_payload(text:, voice:, model:, language:, config:, audio_format:, sample_rate:, bitrate:)
        settings = config_hash(config).merge(compact(
          audio_format: audio_format, sample_rate: sample_rate, bitrate: bitrate
        ) || {})
        format = settings.fetch(:audio_format, settings.fetch("audio_format", "wav"))
        validate_content!(text, voice, language)
        validate_audio_settings!(settings, format)

        compact(settings.merge(text: text, voice: voice, model: model, language: language, audio_format: format))
      rescue ArgumentError
        raise ValidationError, "invalid TTS configuration"
      end

      def validate_content!(text, voice, language)
        valid_text = text.is_a?(String) && text.length.between?(1, 5000)
        raise ValidationError, "text must contain 1..5000 characters" unless valid_text
        raise ValidationError, "voice is required" if voice.to_s.empty?
        raise ValidationError, "language is required" if language.to_s.empty?
      end

      def validate_audio_settings!(settings, format)
        rate = settings[:sample_rate] || settings["sample_rate"]
        selected_bitrate = settings[:bitrate] || settings["bitrate"]
        speed = settings[:speed] || settings["speed"]
        raise ValidationError, "unsupported audio_format" unless AUDIO_FORMATS.include?(format.to_s)
        raise ValidationError, "unsupported sample_rate" if rate && !SAMPLE_RATES.include?(Integer(rate))
        raise ValidationError, "unsupported bitrate" if selected_bitrate && !BITRATES.include?(Integer(selected_bitrate))
        raise ValidationError, "speed must be between 0.7 and 1.3" if speed && !Float(speed).between?(0.7, 1.3)
      end

      def output_io(output)
        if output.respond_to?(:write)
          [output, false]
        else
          [::File.open(output.to_s, "wb"), true]
        end
      end
    end
  end
end
