# frozen_string_literal: true

require "json"

module Soniox
  module Realtime
    class Session
      attr_reader :state

      def initialize(instrumenter: nil)
        @instrumenter = instrumenter
        @state = :initialized
        @state_mutex = Mutex.new
        @events = EventQueue.new
        @callbacks = Hash.new { |hash, key| hash[key] = [] }
      end

      def on(type, &block)
        raise ArgumentError, "block required" unless block

        @callbacks[type.to_sym] << block
        self
      end

      def each_event(&block) = block ? @events.each(&block) : @events.each
      def next_event(timeout: nil) = @events.pop(timeout: timeout)
      def open? = %i[open paused finishing].include?(@state)
      def closed? = %i[closed finished failed].include?(@state)

      private

      def transition!(to:, from:)
        @state_mutex.synchronize do
          allowed = Array(from)
          raise Soniox::StateError, "cannot transition #{@state} to #{to}" unless allowed.include?(@state)

          @state = to
        end
      end

      def emit(event)
        @events << event
        @callbacks[event.type].each { |callback| callback.call(event) }
        event
      end

      def parse_json(payload)
        JSON.parse(payload.to_s)
      rescue JSON::ParserError => e
        raise Soniox::RealtimeError.new("Malformed realtime response", details: {cause: e.class.name})
      end

      def realtime_error(payload, cause: nil)
        Soniox::RealtimeError.new(
          payload["error_message"] || cause&.message || "Realtime connection failed",
          status: payload["error_code"],
          error_type: payload["error_type"],
          request_id: payload["request_id"],
          details: cause ? {cause: cause.class.name} : nil
        )
      end

      def instrument(operation, payload = {}, &)
        return yield unless @instrumenter

        @instrumenter.call("realtime.soniox", payload.merge(operation: operation), &)
      end
    end
  end
end
