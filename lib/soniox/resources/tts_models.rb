# frozen_string_literal: true

module Soniox
  module Resources
    class TTSModels < Base
      def list = request_get("/tts-models", type: Types::TtsModels)
    end
  end
end
