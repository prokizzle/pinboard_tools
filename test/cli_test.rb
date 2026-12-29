# frozen_string_literal: true

require "test_helper"

class CLITest < Minitest::Test
  TOKEN = "testuser:0123456789ABCDEF"
  JSON_HEADERS = { "Content-Type" => "application/json" }.freeze

  def setup
    @dir = Dir.mktmpdir
    PinboardTools::CLI.client_factory = ->(token) { PinboardTools::Pinboard::Client.new(token: token, sleeper: ->(_) {}) }
  end

  def teardown
    PinboardTools::CLI.client_factory = nil
    FileUtils.remove_entry(@dir)
  end

  def env(**extra)
    { "PINBOARD_TOKEN" => TOKEN, "ANTHROPIC_API_KEY" => nil, "PINBOARD_TOOLS_MODEL" => nil,
      "XDG_CONFIG_HOME" => @dir }.merge(extra)
  end

  def stub_pinboard_and_page
    posts = [{ "href" => "https://example.com/a", "description" => "Example A", "extended" => "",
               "time" => "2026-01-02T03:04:05Z", "shared" => "no", "toread" => "no", "tags" => "" }]
    stub_request(:get, %r{api\.pinboard\.in/v1/posts/all}).to_return(body: JSON.generate(posts), headers: JSON_HEADERS)
    stub_request(:get, %r{api\.pinboard\.in/v1/tags/get}).to_return(body: '{"ruby":"4"}', headers: JSON_HEADERS)
    stub_request(:get, "https://example.com/a")
      .to_return(body: "<title>Ruby tips</title>", headers: { "Content-Type" => "text/html" })
  end

  def test_version
    out, = capture_io { PinboardTools::CLI.start(["version"]) }

    assert_equal "1.0.0\n", out
  end

  def test_version_flag
    out, = capture_io { PinboardTools::CLI.start(["--version"]) }

    assert_equal "1.0.0\n", out
  end

  def test_exit_on_failure
    assert_predicate PinboardTools::CLI, :exit_on_failure?
  end

  def test_missing_token_exits_with_config_code
    error = nil
    _, err = with_env(env("PINBOARD_TOKEN" => nil)) do
      capture_io { error = assert_raises(SystemExit) { PinboardTools::CLI.start(["tag"]) } }
    end

    assert_equal 2, error.status
    assert_includes err, "pinboard_tools init"
  end

  def test_ai_without_key_warns_and_uses_keywords
    stub_pinboard_and_page
    out, err = with_env(env) { capture_io { PinboardTools::CLI.start(%w[tag --ai --dry-run]) } }

    assert_includes err, "ANTHROPIC_API_KEY is not set; using keyword matching."
    assert_includes out, "https://example.com/a  +ruby"
    assert_not_requested :any, /api\.anthropic\.com/
  end

  def test_tag_dry_run_end_to_end
    stub_pinboard_and_page
    out, = with_env(env) { capture_io { PinboardTools::CLI.start(%w[tag --dry-run]) } }

    assert_includes out, "would update 1"
    assert_not_requested :get, %r{posts/add}
  end

  def test_tag_passes_filter
    stub_pinboard_and_page
    with_env(env) { capture_io { PinboardTools::CLI.start(%w[tag ruby --dry-run]) } }

    assert_requested(:get, %r{posts/all}) { |req| req.uri.query.include?("tag=ruby") }
  end

  def test_api_error_exits_with_failure_code
    stub_request(:get, %r{posts/all}).to_return(status: 500)
    error = nil
    _, err = with_env(env) { capture_io { error = assert_raises(SystemExit) { PinboardTools::CLI.start(["tag"]) } } }

    assert_equal 1, error.status
    refute_includes err, "0123456789ABCDEF"
  end
end
