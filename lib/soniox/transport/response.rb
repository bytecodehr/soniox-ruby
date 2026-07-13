# frozen_string_literal: true

require "json"

module Soniox
  module Transport
    class Response
      attr_reader :status, :headers

      def initialize(status:, headers: {}, body: "", chunks: nil)
        @status = Integer(status)
        @headers = headers.to_h.transform_keys { |key| key.to_s.downcase }.freeze
        @body = body.nil? ? nil : body.to_s.b.freeze
        @chunks = chunks
        @stream_consumed = false
        @body_mutex = Mutex.new
      end

      def success?
        status.between?(200, 299)
      end

      def json
        JSON.parse(body)
      end

      def body
        return @body if @body

        @body_mutex.synchronize do
          return @body if @body

          @body = consume_stream.to_a.join.b.freeze
        end
      end

      def header(name)
        headers[name.to_s.downcase]
      end

      def each_chunk(chunk_size: 16_384)
        return enum_for(__method__, chunk_size: chunk_size) unless block_given?

        if @body
          offset = 0
          while offset < @body.bytesize
            yield @body.byteslice(offset, chunk_size)
            offset += chunk_size
          end
        else
          consume_stream.each { |chunk| yield chunk.to_s.b }
        end
      end

      private

      def consume_stream
        return [].each if @stream_consumed || !@chunks

        @stream_consumed = true
        @chunks.each
      end
    end
  end
end
