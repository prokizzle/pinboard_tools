# frozen_string_literal: true

require "test_helper"

# Records the raw request path Net::HTTP is asked to send, before WebMock
# normalizes the URI, so tests can check the exact query encoding.
module RecordRawPaths
  def request(req, body = nil, &)
    (Thread.current[:raw_paths] ||= []) << req.path
    super
  end
end
Net::HTTP.prepend(RecordRawPaths)

class PinboardClientTest < Minitest::Test
  Client = PinboardTools::Pinboard::Client
  Post = PinboardTools::Pinboard::Post
  TOKEN = "testuser:0123456789ABCDEF"
  JSON_HEADERS = { "Content-Type" => "application/json" }.freeze

  def setup
    @times = [0.0]
    @sleeps = []
    Thread.current[:raw_paths] = []
  end

  def client
    times = @times
    clock = -> { times.size > 1 ? times.shift : times.first }
    Client.new(token: TOKEN, clock: clock, sleeper: ->(s) { @sleeps << s })
  end

  def stub_api(path, body: nil, status: 200)
    stub_request(:get, %r{\Ahttps://api\.pinboard\.in/v1/#{Regexp.escape(path)}})
      .to_return(status: status, body: body || "{}", headers: JSON_HEADERS)
  end

  def sample_post(**overrides)
    Post.new(url: "https://example.com/a", title: "Example A", description: "Some notes",
             tags: %w[ruby], time: "2026-01-02T03:04:05Z", shared: false, toread: true, **overrides)
  end

  def test_all_posts_parses
    stub_api("posts/all", body: fixture("pinboard/posts_all.json"))
    posts = client.all_posts
    first = posts.first

    assert_equal 3, posts.size
    assert_equal %w[ruby cli], first.tags
    assert first.toread
    refute first.shared
    assert_empty posts.last.tags
    assert_requested(:get, %r{posts/all}) do |req|
      req.uri.query.include?("auth_token=") && req.uri.query.include?("format=json")
    end
  end

  def test_all_posts_with_tag_filter
    stub_api("posts/all", body: "[]")
    client.all_posts(tag: "ruby")

    assert_requested(:get, %r{posts/all}) { |req| req.uri.query.include?("tag=ruby") }
  end

  def test_tags_parses_counts
    stub_api("tags/get", body: fixture("pinboard/tags_get.json"))

    assert_equal({ "ruby" => 12, "cli" => 3, "c++" => 1 }, client.tags)
  end

  def test_throttles_between_calls
    stub_api("tags/get", body: "{}")
    @times = [0.0, 1.0]
    c = client
    c.tags
    c.tags

    assert_equal [2.0], @sleeps
  end

  def test_posts_all_twice_within_5_minutes_waits
    stub_api("posts/all", body: "[]")
    @times = [0.0, 10.0]
    c = client
    c.all_posts
    c.all_posts

    assert_equal [290.0], @sleeps
  end

  def test_429_backs_off_doubling
    stub_request(:get, %r{posts/all})
      .to_return({ status: 429 }, { status: 429 }, { status: 200, body: "[]", headers: JSON_HEADERS })

    assert_empty client.all_posts
    assert_equal [3.0, 6.0], @sleeps.first(2)
  end

  def test_429_exhausted_raises
    stub_api("posts/all", status: 429)
    error = assert_raises(PinboardTools::RateLimitedError) { client.all_posts }

    assert_equal "posts/all", error.api_method
    assert_equal 429, error.status
  end

  def test_401_raises_auth_error_without_token
    stub_api("posts/all", status: 401)
    error = assert_raises(PinboardTools::AuthError) { client.all_posts }

    refute_includes error.message, "0123456789ABCDEF"
    assert_includes error.message, "posts/all"
  end

  def test_server_error_names_method_not_url
    stub_api("tags/get", status: 500)
    error = assert_raises(PinboardTools::ApiError) { client.tags }

    assert_includes error.message, "tags/get"
    refute_includes error.message, "auth_token"
  end

  def test_network_error_wrapped
    stub_request(:get, %r{tags/get}).to_timeout
    error = assert_raises(PinboardTools::ApiError) { client.tags }

    refute_includes error.message, "0123456789ABCDEF"
  end

  def test_add_params_preserve_fields
    stub_api("posts/add", body: fixture("pinboard/done.json"))

    assert_equal :done, client.add(sample_post)
    assert_requested(:get, %r{posts/add}) do |req|
      q = URI.decode_www_form(req.uri.query).to_h
      q["dt"] == "2026-01-02T03:04:05Z" && q["shared"] == "no" && q["toread"] == "yes" &&
        q["extended"] == "Some notes" && q["replace"] == "yes" && q["description"] == "Example A"
    end
  end

  def test_add_encodes_plus_in_tags
    stub_api("posts/add", body: fixture("pinboard/done.json"))
    client.add(sample_post(tags: ["c++", "café"]))
    raw = Thread.current[:raw_paths].find { |path| path.include?("posts/add") }

    assert_includes raw, "tags=c%2B%2B+caf%C3%A9"
    assert_requested(:get, %r{posts/add}) { |req| URI.decode_www_form(req.uri.query).to_h["tags"] == "c++ café" }
  end

  def test_add_exists_returns_exists
    stub_api("posts/add", body: fixture("pinboard/exists.json"))

    assert_equal :exists, client.add(sample_post, replace: false)
    assert_requested(:get, %r{posts/add}) { |req| req.uri.query.include?("replace=no") }
  end

  def test_add_other_result_raises
    stub_api("posts/add", body: '{"result_code":"something went wrong"}')
    error = assert_raises(PinboardTools::ApiError) { client.add(sample_post) }

    assert_equal "posts/add", error.api_method
  end

  def test_verify_token_returns_username
    stub_api("user/api_token", body: fixture("pinboard/api_token.json"))

    assert_equal "testuser", client.verify_token
  end

  def test_post_from_api_flags
    post = Post.from_api("href" => "u", "description" => "t", "extended" => nil, "tags" => nil,
                         "time" => "x", "shared" => "yes", "toread" => "no")

    assert post.shared
    refute post.toread
    assert_empty post.tags
  end
end
