# frozen_string_literal: true

require "test_helper"

class AddressGuardTest < Minitest::Test
  Guard = PinboardTools::Metadata::AddressGuard

  def test_public_addresses_allowed
    %w[203.0.113.10 8.8.8.8 2606:4700::1111].each { |ip| assert Guard.public?(ip), "expected #{ip} to be public" }
  end

  def test_non_public_addresses_refused
    %w[
      0.0.0.0 10.0.0.1 100.64.0.1 127.0.0.1 127.8.8.8 169.254.169.254 172.16.0.1 172.31.255.255
      192.168.1.1 :: ::1 fc00::1 fd12:3456::1 fe80::1 ::ffff:127.0.0.1 ::ffff:10.0.0.1 224.0.0.1 ff02::1
    ].each { |ip| refute Guard.public?(ip), "expected #{ip} to be refused" }
  end

  def test_unparseable_address_refused
    refute Guard.public?("not-an-ip")
  end
end
