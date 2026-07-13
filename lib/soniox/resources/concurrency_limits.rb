# frozen_string_literal: true

module Soniox
  module Resources
    class ConcurrencyLimits < Base
      def get = request_get("/concurrency-limits", type: Types::ConcurrencyLimits)
    end
  end
end
