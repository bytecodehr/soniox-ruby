# frozen_string_literal: true

require "timeout"

module Soniox
  module Realtime
    class EventQueue
      include Enumerable

      CLOSED = Object.new.freeze

      def initialize
        @queue = Queue.new
        @closed = false
        @mutex = Mutex.new
      end

      def push(event)
        @mutex.synchronize do
          return false if @closed

          @queue << event
          true
        end
      end
      alias << push

      def close
        @mutex.synchronize do
          return false if @closed

          @closed = true
          @queue << CLOSED
          true
        end
      end

      def pop(timeout: nil)
        item = timeout ? Timeout.timeout(timeout) { @queue.pop } : @queue.pop
        return nil if item.equal?(CLOSED)

        item
      rescue Timeout::Error
        nil
      end

      def each
        return enum_for(__method__) unless block_given?

        while (event = pop)
          yield event
        end
      end
    end
  end
end
