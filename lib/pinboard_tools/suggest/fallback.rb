# frozen_string_literal: true

module PinboardTools
  module Suggest
    # Uses the primary suggester and falls back on SuggestionError. Warns once,
    # and stops calling the primary after max_failures consecutive failures.
    class Fallback
      def initialize(primary:, fallback:, warn_io:, max_failures: 3)
        @primary = primary
        @fallback = fallback
        @warn_io = warn_io
        @max_failures = max_failures
        @failures = 0
        @warned = false
      end

      def suggest(post:, page:, vocabulary:)
        return @fallback.suggest(post:, page:, vocabulary:) if @failures >= @max_failures

        result = @primary.suggest(post:, page:, vocabulary:)
        @failures = 0
        result
      rescue SuggestionError => e
        record_failure(e)
        @fallback.suggest(post:, page:, vocabulary:)
      end

      private

      def record_failure(error)
        @failures += 1
        return if @warned

        @warned = true
        @warn_io.puts "AI tagging failed (#{error.class}); using keyword matching."
      end
    end
  end
end
