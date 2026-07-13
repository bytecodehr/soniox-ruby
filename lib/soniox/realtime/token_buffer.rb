# frozen_string_literal: true

module Soniox
  module Realtime
    # Thread-safe aggregate of finalized and current non-final STT tokens.
    class TokenBuffer
      CONTROL_TOKENS = %w[<fin> <end>].freeze

      def initialize
        @mutex = Mutex.new
        @final_tokens = []
        @non_final_tokens = []
      end

      def update(tokens)
        normalized = Array(tokens).map { |token| immutable_token(token) }
        finalized, provisional = normalized.partition { |token| token[:is_final] }
        @mutex.synchronize do
          @final_tokens.concat(finalized)
          @non_final_tokens = provisional
        end
        self
      end

      def final_tokens
        @mutex.synchronize { @final_tokens.dup.freeze }
      end

      def non_final_tokens
        @mutex.synchronize { @non_final_tokens.dup.freeze }
      end

      def tokens
        @mutex.synchronize { (@final_tokens + @non_final_tokens).freeze }
      end

      def final_text = text_for(final_tokens)
      def non_final_text = text_for(non_final_tokens)
      def text = text_for(tokens)

      private

      def immutable_token(token)
        raise Soniox::RealtimeError, "Realtime STT token must be an object" unless token.respond_to?(:to_h)

        token.to_h.each_with_object({}) do |(key, value), result|
          result[key.to_sym] = deep_immutable(value)
        end.freeze
      end

      def deep_immutable(value)
        case value
        when Hash
          value.each_with_object({}) { |(key, item), result| result[key] = deep_immutable(item) }.freeze
        when Array
          value.map { |item| deep_immutable(item) }.freeze
        when String
          value.dup.freeze
        else
          value.freeze
        end
      end

      def text_for(tokens)
        tokens.filter_map do |token|
          text = token[:text]
          text unless CONTROL_TOKENS.include?(text)
        end.join.freeze
      end
    end
  end
end
