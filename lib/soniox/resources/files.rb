# frozen_string_literal: true

require_relative "file_input"

module Soniox
  module Resources
    class Files < Base
      def list(limit: 100, cursor: nil)
        validate_limit!(limit)
        request_get("/files", params: {limit: limit, cursor: cursor}, type: Types::FilesPage)
      end

      def count = request_get("/files/count", type: Types::Count)

      def each(limit: 100)
        return enum_for(__method__, limit: limit) unless block_given?

        cursor = nil
        seen_cursors = {}
        loop do
          page = list(limit: limit, cursor: cursor)
          page.files.each { |file| yield file }
          cursor = page.next_page_cursor
          break if cursor.to_s.empty?

          raise StateError, "Soniox pagination cursor repeated" if seen_cursors.key?(cursor)

          seen_cursors[cursor] = true
        end
      end
      alias list_all each

      def get(file_id)
        validate_id!(file_id, "file_id")
        request_get("/files/#{file_id}", type: Types::File)
      end

      def get_or_nil(file_id)
        get(file_id)
      rescue NotFoundError
        nil
      end
      alias get_or_none get_or_nil

      def delete(file_id)
        validate_id!(file_id, "file_id")
        request_delete("/files/#{file_id}")
      end

      def delete_if_exists(file_id)
        delete(file_id)
      rescue NotFoundError
        nil
      end

      def upload(file, filename: nil, client_reference_id: nil, content_type: nil)
        io, effective_filename, close_after = FileInput.normalize(file, filename: filename)
        request_post("/files", data: {client_reference_id: client_reference_id},
                               files: {file: [effective_filename, io, content_type]}, type: Types::File)
      ensure
        io&.close if close_after
      end

      def delete_all(limit: 100)
        each(limit: limit) { |file| delete_if_exists(file.id) }
        nil
      end
    end
  end
end
