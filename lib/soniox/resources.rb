# frozen_string_literal: true

require_relative "resources/base"
require_relative "resources/files"
require_relative "resources/stt"
require_relative "resources/tts"
require_relative "resources/models"
require_relative "resources/tts_models"
require_relative "resources/voices"
require_relative "resources/usage_logs"
require_relative "resources/concurrency_limits"
require_relative "resources/auth"
require_relative "resources/webhooks"

module Soniox
  module Resources
    RESOURCE_CLASSES = {
      "files" => Files,
      "stt" => STT,
      "tts" => TTS,
      "models" => Models,
      "tts_models" => TTSModels,
      "voices" => Voices,
      "usage_logs" => UsageLogs,
      "concurrency_limits" => ConcurrencyLimits,
      "auth" => Auth,
      "webhooks" => Webhooks
    }.freeze

    OPENAPI_BINDINGS = {
      ["get", "/v1/files"] => "files.list",
      ["post", "/v1/files"] => "files.upload",
      ["get", "/v1/files/count"] => "files.count",
      ["get", "/v1/files/{file_id}"] => "files.get",
      ["delete", "/v1/files/{file_id}"] => "files.delete",
      ["get", "/v1/transcriptions"] => "stt.list",
      ["post", "/v1/transcriptions"] => "stt.create",
      ["get", "/v1/transcriptions/count"] => "stt.count",
      ["get", "/v1/transcriptions/{transcription_id}"] => "stt.get",
      ["delete", "/v1/transcriptions/{transcription_id}"] => "stt.delete",
      ["get", "/v1/transcriptions/{transcription_id}/transcript"] => "stt.get_transcript",
      ["get", "/v1/models"] => "models.list",
      ["get", "/v1/tts-models"] => "tts_models.list",
      ["post", "/tts"] => "tts.generate",
      ["post", "/v1/auth/temporary-api-key"] => "auth.create_temporary_api_key",
      ["get", "/v1/usage-logs"] => "usage_logs.list",
      ["get", "/v1/concurrency-limits"] => "concurrency_limits.get"
    }.freeze

    module_function

    def binding_executable?(binding)
      resource_name, method_name = binding.to_s.split(".", 2)
      resource_class = RESOURCE_CLASSES[resource_name]
      resource_class && method_name && resource_class.public_method_defined?(method_name.to_sym)
    end

    def binding_errors(operations)
      Array(operations).filter_map do |operation|
        binding = OPENAPI_BINDINGS[operation]
        if binding.nil?
          "missing binding for #{operation.first.upcase} #{operation.last}"
        elsif !binding_executable?(binding)
          "invalid binding #{binding.inspect} for #{operation.first.upcase} #{operation.last}"
        end
      end
    end
  end
end
