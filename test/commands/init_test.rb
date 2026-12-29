# frozen_string_literal: true

require "test_helper"

class InitCommandTest < Minitest::Test
  TOKEN = "testuser:0123456789ABCDEF"

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "pinboard_tools", "config.yml")
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def run_init(input)
    factory = ->(token) { PinboardTools::Pinboard::Client.new(token: token, sleeper: ->(_) {}) }
    PinboardTools::Commands::Init.new(config_path: @path, prompt: -> { input }, out: @out, err: @err,
                                      client_factory: factory).run
  end

  def stub_token_check(status:, body: fixture("pinboard/api_token.json"))
    stub_request(:get, %r{\Ahttps://api\.pinboard\.in/v1/user/api_token})
      .to_return(status: status, body: body, headers: { "Content-Type" => "application/json" })
  end

  def test_saves_valid_token
    stub_token_check(status: 200)

    assert_equal 0, run_init("#{TOKEN}\n")
    assert_path_exists @path
    assert_includes @out.string, "Saved token for testuser"
    assert_includes @out.string, @path
    refute_includes @out.string + @err.string, "0123456789ABCDEF"
  end

  def test_rejects_malformed
    assert_equal 2, run_init("bad")
    refute_path_exists @path
    assert_not_requested :any, /pinboard/
  end

  def test_rejects_nil_input
    assert_equal 2, run_init(nil)
  end

  def test_rejected_by_pinboard
    stub_token_check(status: 401, body: "")

    assert_equal 2, run_init(TOKEN)
    assert_includes @err.string, "Pinboard rejected that token."
    refute_path_exists @path
  end

  def test_network_failure_exits_one
    stub_request(:get, %r{user/api_token}).to_timeout

    assert_equal 1, run_init(TOKEN)
    refute_path_exists @path
  end
end
