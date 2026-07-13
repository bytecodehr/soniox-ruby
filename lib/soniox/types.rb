# frozen_string_literal: true

require "time"

module Soniox
  module Types
    class Value
      class << self
        def fields
          @fields ||= {}
        end

        def field(name, type = nil)
          fields[name.to_sym] = type
          define_method(name) { @attributes[name.to_sym] }
        end

        def inherited(child)
          super
          child.instance_variable_set(:@fields, fields.dup)
        end
      end

      attr_reader :extra

      def initialize(attributes = nil, **keywords)
        raw = attributes.nil? ? keywords : attributes.to_h.merge(keywords)
        raw = raw.transform_keys { |key| key.to_s.to_sym }
        known, unknown = raw.partition { |key, _| self.class.fields.key?(key) }.map(&:to_h)
        @attributes = self.class.fields.each_with_object({}) do |(key, type), output|
          output[key] = convert(known[key], type)
        end.freeze
        @extra = unknown.transform_values { |value| convert(value, nil) }.freeze
        freeze
      end

      def [](key)
        @attributes.fetch(key.to_sym) { @extra[key.to_sym] }
      end

      def to_h
        @attributes.merge(@extra).transform_values { |value| unwrap(value) }
      end

      def deconstruct_keys(_keys)
        @attributes.merge(@extra)
      end

      def method_missing(name, *args)
        return @extra[name] if args.empty? && @extra.key?(name)

        super
      end

      def respond_to_missing?(name, include_private = false)
        @extra.key?(name) || super
      end

      private

      def convert(value, type)
        return nil if value.nil?
        return value.map { |item| convert(item, type.first) }.freeze if type.is_a?(Array)
        return type.new(value) if type.is_a?(Class) && type <= Value
        return Time.iso8601(value) if type == Time && value.is_a?(String)

        case value
        when Hash then Object.new(value)
        when Array then value.map { |item| convert(item, nil) }.freeze
        else value.freeze
        end
      rescue ArgumentError
        value.freeze
      end

      def unwrap(value)
        case value
        when Value then value.to_h
        when Array then value.map { |item| unwrap(item) }
        when Time then value.iso8601
        else value
        end
      end
    end

    class Object < Value; end

    class File < Value
      field :id
      field :filename
      field :size
      field :created_at, Time
      field :client_reference_id
    end

    class FilesPage < Value
      field :files, [File]
      field :next_page_cursor
    end

    class Count < Value
      field :total
      field :public_api
      field :playground
    end

    class Voice < Value
      field :id
      field :name
      field :filename
      field :created_at, Time
      field :models, [Object]
    end

    class VoicesPage < Value
      field :voices, [Voice]
      field :next_page_cursor
    end

    class Transcription < Value
      field :id
      field :status
      field :created_at, Time
      field :model
      field :audio_url
      field :file_id
      field :filename
      field :language_hints
      field :enable_speaker_diarization
      field :enable_language_identification
      field :audio_duration_ms
      field :error_type
      field :error_message
      field :client_reference_id
    end

    class TranscriptionsPage < Value
      field :transcriptions, [Transcription]
      field :next_page_cursor
    end

    class Transcript < Value
      field :id
      field :text
      field :tokens, [Object]
    end

    class Models < Value
      field :models, [Object]
    end

    class TtsModels < Value
      field :models, [Object]
      field :tts_models, [Object]
    end

    class UsageLog < Value; end

    class UsageLogsPage < Value
      field :usage_logs, [UsageLog]
      field :next_page_cursor
    end

    class ConcurrencyLimits < Value
      field :project, Object
      field :organization, Object
    end

    class TemporaryApiKey < Value
      field :api_key
      field :expires_at, Time
    end

    class WebhookEvent < Value
      field :id
      field :status
    end

    class WebhookAuth < Value
      field :name
      field :value
    end

    GetFilesResponse = FilesPage
    GetFilesCountResponse = Count
    GetVoicesResponse = VoicesPage
    GetVoicesCountResponse = Count
    GetTranscriptionsResponse = TranscriptionsPage
    GetTranscriptionsCountResponse = Count
    TranscriptionTranscript = Transcript
    GetModelsResponse = Models
    GetTtsModelsResponse = TtsModels
    GetUsageLogsResponse = UsageLogsPage
    GetConcurrencyLimitsResponse = ConcurrencyLimits
    CreateTemporaryApiKeyResponse = TemporaryApiKey
    WebhookAuthConfig = WebhookAuth

    class TranscriptionConfig < Value; end
    class TtsConfig < Value; end
    CreateTranscriptionConfig = TranscriptionConfig
    CreateTtsConfig = TtsConfig
  end
end
