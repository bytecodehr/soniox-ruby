# frozen_string_literal: true

module Soniox
  module Realtime
    # Runs a bounded, stoppable keep-alive callback for paused realtime streams.
    class KeepAlive
      def initialize(interval:, &callback)
        raise ArgumentError, "callback required" unless callback

        @interval = Float(interval)
        raise Soniox::ValidationError, "keep-alive interval must be positive" unless @interval.positive?

        @callback = callback
        @mutex = Mutex.new
        @condition = ConditionVariable.new
        @stopped = false
      end

      def start
        @mutex.synchronize do
          return self if @thread&.alive?

          @stopped = false
          @thread = Thread.new { run }
          @thread.name = "soniox-keepalive" if @thread.respond_to?(:name=)
          @thread.report_on_exception = false
        end
        self
      end

      def stop(timeout: 1.0)
        thread = @mutex.synchronize do
          @stopped = true
          @condition.broadcast
          @thread
        end
        thread&.join(timeout) unless thread.equal?(Thread.current)
        self
      end

      private

      def run
        loop do
          stopped = @mutex.synchronize do
            @condition.wait(@mutex, @interval) unless @stopped
            @stopped
          end
          break if stopped

          @callback.call
        rescue StandardError
          break
        end
      end
    end
  end
end
