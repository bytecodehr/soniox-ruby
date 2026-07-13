# frozen_string_literal: true

module Soniox
  module Resources
    class Auth < Base
      USAGE_TYPES = %w[transcribe_websocket tts_rt].freeze

      def create_temporary_api_key(usage_type: "transcribe_websocket", expires_in_seconds: 300,
                                   client_reference_id: nil, single_use: nil, max_session_duration_seconds: nil)
        raise ValidationError, "invalid usage_type" unless USAGE_TYPES.include?(usage_type.to_s)
        raise ValidationError, "expires_in_seconds must be between 1 and 3600" unless expires_in_seconds.to_i.between?(1, 3600)
        if max_session_duration_seconds && !max_session_duration_seconds.to_i.between?(1, 18_000)
          raise ValidationError, "max_session_duration_seconds must be between 1 and 18000"
        end

        request_post("/auth/temporary-api-key", json: {
                       usage_type: usage_type,
                       expires_in_seconds: expires_in_seconds,
                       client_reference_id: client_reference_id,
                       single_use: single_use,
                       max_session_duration_seconds: max_session_duration_seconds
                     }, type: Types::TemporaryApiKey)
      end
    end
  end
end
