# frozen_string_literal: true

require "test_helper"

class VersionTest < Minitest::Test
  def test_version
    assert_equal "1.0.0", PinboardTools::VERSION
  end
end
