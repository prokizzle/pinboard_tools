# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "uri"

module PinboardTools
  module Pinboard
    # Minimal Pinboard v1 client. Owns throttling (one call every 3 s,
    # posts/all every 300 s) and 429 backoff. Errors name the API method,
    # never the URL, because the URL carries the token.
    class Client
      HOST = "api.pinboard.in"
      BASE_PATH = "/v1/"
      MIN_INTERVAL = 3.0
      POSTS_ALL_INTERVAL = 300.0
      BACKOFF_START = 3.0
      MAX_RETRIES = 4
      NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, SocketError, OpenSSL::SSL::SSLError,
                        SystemCallError, IOError, EOFError].freeze

      def initialize(token:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                     sleeper: ->(s) { sleep(s) })
        @token = token
        @clock = clock
        @sleeper = sleeper
        @next_call_at = nil
        @next_all_at = nil
      end

      def inspect
        "#<#{self.class.name}>"
      end

      def all_posts(tag: nil)
        params = tag ? { "tag" => tag } : {}
        data = call("posts/all", params)
        data = data["posts"] if data.is_a?(Hash)
        Array(data).map { |h| Post.from_api(h) }
      end

      def tags
        data = call("tags/get")
        return {} unless data.is_a?(Hash)

        data.to_h { |name, count| [name, count_value(count)] }
      end

      def verify_token
        data = call("user/api_token")
        unless data.is_a?(Hash) && data["result"]
          raise ApiError.new("Unexpected Pinboard response from user/api_token", api_method: "user/api_token")
        end

        @token.split(":", 2).first
      end

      def add(post, replace: true)
        code = call("posts/add", post.to_add_params(replace:))["result_code"].to_s
        return :done if code == "done"
        return :exists if code == "item already exists"

        raise ApiError.new("Pinboard posts/add failed: #{code}", api_method: "posts/add")
      end

      private

      def call(path, params = {})
        throttle(path)
        backoff = BACKOFF_START
        attempts = 0
        loop do
          response = http_get(path, params)
          return parse(path, response) unless response.code == "429"

          attempts += 1
          raise rate_limited(path) if attempts > MAX_RETRIES

          wait(backoff)
          backoff *= 2
        end
      end

      def throttle(path)
        now = @clock.call
        ready = [@next_call_at, (@next_all_at if path == "posts/all")].compact.max
        delay = ready ? ready - now : 0
        wait(delay) if delay.positive?
        start = now + [delay, 0].max
        @next_call_at = start + MIN_INTERVAL
        @next_all_at = start + POSTS_ALL_INTERVAL if path == "posts/all"
      end

      def wait(seconds)
        @sleeper.call(seconds)
        @next_call_at += seconds if @next_call_at
      end

      def http_get(path, params)
        query = URI.encode_www_form(params.merge("auth_token" => @token, "format" => "json"))
        Net::HTTP.start(HOST, 443, use_ssl: true, open_timeout: 10, read_timeout: 30) do |http|
          http.get("#{BASE_PATH}#{path}?#{query}")
        end
      rescue *NETWORK_ERRORS => e
        raise ApiError.new("Could not reach Pinboard for #{path} (#{e.class})", api_method: path)
      end

      def parse(path, response)
        status = response.code.to_i
        check_status(path, status)
        JSON.parse(response.body.to_s)
      rescue JSON::ParserError
        raise ApiError.new("Pinboard returned invalid JSON for #{path}", api_method: path, status: status)
      end

      def check_status(path, status)
        if [401, 403].include?(status)
          raise AuthError.new("Pinboard rejected the API token (#{path}, HTTP #{status})",
                              api_method: path, status: status)
        end
        return if status.between?(200, 299)

        raise ApiError.new("Pinboard returned HTTP #{status} for #{path}", api_method: path, status: status)
      end

      def rate_limited(path)
        RateLimitedError.new("Pinboard rate limit hit on #{path}", api_method: path, status: 429)
      end

      def count_value(count)
        Integer(count.to_s, 10)
      rescue ArgumentError
        0
      end
    end
  end
end
