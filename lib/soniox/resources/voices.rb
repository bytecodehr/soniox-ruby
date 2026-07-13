# frozen_string_literal: true

require_relative "file_input"

module Soniox
  module Resources
    class Voices < Base
      def list(limit: 100, cursor: nil)
        validate_limit!(limit)
        request_get("/voices", params: {limit: limit, cursor: cursor}, type: Types::VoicesPage)
      end

      def count = request_get("/voices/count", type: Types::Count)

      def each(limit: 100)
        return enum_for(__method__, limit: limit) unless block_given?

        cursor = nil
        seen_cursors = {}
        loop do
          page = list(limit: limit, cursor: cursor)
          page.voices.each { |voice| yield voice }
          cursor = page.next_page_cursor
          break if cursor.to_s.empty?

          raise StateError, "Soniox pagination cursor repeated" if seen_cursors.key?(cursor)

          seen_cursors[cursor] = true
        end
      end
      alias list_all each

      def get(voice_id)
        validate_id!(voice_id, "voice_id")
        request_get("/voices/#{voice_id}", type: Types::Voice)
      end

      def get_or_nil(voice_id)
        get(voice_id)
      rescue NotFoundError
        nil
      end
      alias get_or_none get_or_nil

      def create(file, name:, filename: nil, content_type: nil)
        raise ValidationError, "name is required" if name.to_s.strip.empty?

        io, effective_filename, close_after = FileInput.normalize(file, filename: filename)
        request_post("/voices", data: {name: name}, files: {file: [effective_filename, io, content_type]}, type: Types::Voice)
      ensure
        io&.close if close_after
      end

      def recompute(voice_id, model: nil)
        validate_id!(voice_id, "voice_id")
        request_post("/voices/#{voice_id}/recompute", json: {model: model}, type: Types::Voice)
      end

      def delete(voice_id)
        validate_id!(voice_id, "voice_id")
        request_delete("/voices/#{voice_id}")
      end

      def delete_if_exists(voice_id)
        delete(voice_id)
      rescue NotFoundError
        nil
      end
    end
  end
end
