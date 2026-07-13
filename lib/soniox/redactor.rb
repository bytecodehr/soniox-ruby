# frozen_string_literal: true

module Soniox
  module Redactor
    REDACTED = "[REDACTED]"
    SECRET_KEYS = /(?:api.?key|authorization|secret|token|password|webhook_auth_header_value)/i
    CONTENT_KEYS = /(?:audio|transcript|text|content|context)/i

    module_function

    def call(value, redact_content: true)
      case value
      when Hash
        value.each_with_object({}) do |(key, item), output|
          output[key] = if key.to_s.match?(SECRET_KEYS) || (redact_content && key.to_s.match?(CONTENT_KEYS))
                          REDACTED
                        else
                          call(item, redact_content: redact_content)
                        end
        end
      when Array
        value.map { |item| call(item, redact_content: redact_content) }
      else
        value
      end
    end
  end
end
