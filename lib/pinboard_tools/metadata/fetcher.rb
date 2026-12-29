# frozen_string_literal: true

require "net/http"
require "openssl"
require "uri"
require "zlib"

module PinboardTools
  module Metadata
    # status is one of :ok, :dead, :not_html, :error, :unsupported, :refused.
    FetchResult = Data.define(:status, :page, :detail) do
      def self.of(status, detail = nil, page: nil)
        new(status: status, page: page, detail: detail)
      end
    end

    # Fetches a page with bounded time, redirects and body size, then parses it.
    # Every hop's host is resolved and checked by AddressGuard, and the
    # connection is pinned to the checked address so DNS rebinding cannot
    # swap in an internal one.
    class Fetcher
      USER_AGENT = "pinboard_tools/1.0 (+https://github.com/prokizzle/pinboard_tools)"
      ACCEPT = "text/html,application/xhtml+xml"
      HTML_TYPES = %w[text/html application/xhtml+xml].freeze
      SCHEMES = %w[http https].freeze
      ERRORS = [SocketError, OpenSSL::SSL::SSLError, SystemCallError, IOError, EOFError,
                Net::HTTPBadResponse, Net::ProtocolError, URI::Error, Zlib::Error].freeze

      # Raised internally when a hop's host resolves to a non-public address.
      class Refused < StandardError; end

      def initialize(open_timeout: 5, read_timeout: 10, max_redirects: 5, max_bytes: 1_048_576, resolver: nil)
        @resolver = resolver || ->(host) { AddressGuard.resolve(host, timeout: open_timeout) }
        @open_timeout = open_timeout
        @read_timeout = read_timeout
        @max_redirects = max_redirects
        @max_bytes = max_bytes
      end

      def fetch(url)
        uri = http_uri(url)
        return FetchResult.of(:unsupported, "unsupported scheme") unless uri

        follow(uri)
      rescue Refused => e
        FetchResult.of(:refused, e.message)
      rescue Net::OpenTimeout, Net::ReadTimeout => e
        FetchResult.of(:error, "timeout (#{e.class})")
      rescue *ERRORS => e
        FetchResult.of(:error, e.class.name)
      end

      private

      def follow(uri)
        (@max_redirects + 1).times do
          outcome = fetch_once(uri)
          return outcome if outcome.is_a?(FetchResult)

          uri = http_uri(outcome)
          return FetchResult.of(:unsupported, "redirect to unsupported scheme") unless uri
        end
        FetchResult.of(:error, "too many redirects")
      end

      # Returns a FetchResult, or a URI string to follow for a redirect.
      def fetch_once(uri)
        connection(uri, checked_address(uri.hostname)).start do |http|
          http.request(build_request(uri)) { |response| return handle(uri, response) }
        end
      end

      # Returns the address to connect to. Refuses the host if any of its
      # addresses is not public.
      def checked_address(host)
        addresses = Array(@resolver.call(host))
        raise SocketError, "no address for host" if addresses.empty?

        bad = addresses.find { |ip| !AddressGuard.public?(ip) }
        raise Refused, "refused non-public address #{bad}" if bad

        addresses.first
      end

      def connection(uri, ip)
        http = Net::HTTP.new(uri.hostname, uri.port)
        http.ipaddr = ip
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = @open_timeout
        http.read_timeout = @read_timeout
        http
      end

      def build_request(uri)
        request = Net::HTTP::Get.new(uri)
        request["User-Agent"] = USER_AGENT
        request["Accept"] = ACCEPT
        request
      end

      def handle(uri, response)
        code = response.code.to_i
        return URI.join(uri.to_s, response["Location"]).to_s if redirect?(code, response)
        return FetchResult.of(:dead, "HTTP #{code}") if [404, 410].include?(code)
        return FetchResult.of(:error, "HTTP #{code}") unless code.between?(200, 299)

        html_result(response)
      end

      def redirect?(code, response)
        code.between?(300, 399) && !response["Location"].to_s.empty?
      end

      def html_result(response)
        type, charset = content_type(response["Content-Type"])
        return FetchResult.of(:not_html, type || "unknown content type") unless HTML_TYPES.include?(type)

        page = Parser.parse(read_limited(response), encoding: charset)
        FetchResult.of(:ok, page: page)
      end

      def content_type(header)
        return [nil, nil] if header.to_s.strip.empty?

        type = header.split(";").first.strip.downcase
        charset = header[/charset\s*=\s*"?([^";\s]+)/i, 1]
        [type, charset]
      end

      def read_limited(response)
        body = +""
        body.force_encoding(Encoding::BINARY)
        response.read_body do |chunk|
          body << chunk.b
          break if body.bytesize >= @max_bytes
        end
        body.byteslice(0, @max_bytes)
      end

      def http_uri(url)
        uri = URI.parse(url.to_s.strip)
        return nil unless SCHEMES.include?(uri.scheme&.downcase) && uri.host && !uri.host.empty?

        uri
      rescue URI::InvalidURIError
        nil
      end
    end
  end
end
