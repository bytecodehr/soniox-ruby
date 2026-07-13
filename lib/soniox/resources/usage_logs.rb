# frozen_string_literal: true

module Soniox
  module Resources
    class UsageLogs < Base
      SORTS = %w[end_time_asc end_time_desc].freeze

      def list(start_time:, end_time:, limit: 1000, sort: "end_time_asc", cursor: nil)
        validate_limit!(limit)
        raise ValidationError, "start_time is required" if start_time.to_s.empty?
        raise ValidationError, "end_time is required" if end_time.to_s.empty?
        raise ValidationError, "invalid sort" unless SORTS.include?(sort.to_s)

        request_get("/usage-logs", params: {
                      start_time: start_time, end_time: end_time, limit: limit, sort: sort, cursor: cursor
                    }, type: Types::UsageLogsPage)
      end

      def each(start_time:, end_time:, limit: 1000, sort: "end_time_asc")
        return enum_for(__method__, start_time: start_time, end_time: end_time, limit: limit, sort: sort) unless block_given?

        cursor = nil
        seen_cursors = {}
        loop do
          page = list(start_time: start_time, end_time: end_time, limit: limit, sort: sort, cursor: cursor)
          page.usage_logs.each { |entry| yield entry }
          cursor = page.next_page_cursor
          break if cursor.to_s.empty?

          raise StateError, "Soniox pagination cursor repeated" if seen_cursors.key?(cursor)

          seen_cursors[cursor] = true
        end
      end
      alias list_all each
    end
  end
end
