# frozen_string_literal: true

require "ipaddr"
require "socket"

module PinboardTools
  module Metadata
    # Decides whether an IP address is safe to fetch from: refuses loopback,
    # private, link-local, unique-local, carrier-grade NAT, multicast and
    # unspecified addresses, so a bookmarked page cannot redirect the tool to
    # an internal service or the cloud metadata endpoint.
    module AddressGuard
      module_function

      BLOCKED = %w[
        0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16
        224.0.0.0/4 240.0.0.0/4 ::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8
      ].map { |range| IPAddr.new(range) }.freeze

      def public?(ip)
        addr = IPAddr.new(ip.to_s)
        addr = addr.native if addr.ipv4_mapped? || addr.ipv4_compat?
        BLOCKED.none? { |range| range.family == addr.family && range.include?(addr) }
      rescue IPAddr::Error
        false
      end

      # Default resolver: every address the system resolver returns for host.
      def resolve(host, timeout: nil)
        Addrinfo.getaddrinfo(host, nil, nil, :STREAM, timeout: timeout).map(&:ip_address).uniq
      end
    end
  end
end
