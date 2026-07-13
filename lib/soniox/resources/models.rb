# frozen_string_literal: true

module Soniox
  module Resources
    class Models < Base
      def list = request_get("/models", type: Types::Models)
    end
  end
end
