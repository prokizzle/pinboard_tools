# frozen_string_literal: true

module PinboardTools
  class Error < StandardError; end

  class ConfigError < Error; end

  class SuggestionError < Error; end

  # Raised for Pinboard API failures. Messages name the API method path
  # (for example "posts/add"), never the request URL, so the token stays private.
  class ApiError < Error
    attr_reader :api_method, :status

    def initialize(message, api_method:, status: nil)
      super(message)
      @api_method = api_method
      @status = status
    end
  end

  class AuthError < ApiError; end

  class RateLimitedError < ApiError; end
end
