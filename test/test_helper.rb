# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require "minitest/autorun"
require "webmock/minitest"
require "tmpdir"
require "stringio"
require "pinboard_tools"

WebMock.disable_net_connect!

module TestHelpers
  FIXTURES = File.expand_path("fixtures", __dir__)

  # webmock/minitest resets in Minitest::Test#teardown, which test classes
  # that define their own teardown override. Reset before every test instead.
  def before_setup
    super
    WebMock.reset!
  end

  def fixture(name)
    File.read(File.join(FIXTURES, name))
  end

  def with_env(hash)
    saved = hash.keys.to_h { |k| [k, ENV.fetch(k, nil)] }
    hash.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    saved.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end
end

Minitest::Test.include(TestHelpers)
