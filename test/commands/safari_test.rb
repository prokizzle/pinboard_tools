# frozen_string_literal: true

require "test_helper"
require "support/fakes"
require "support/safari_plist"

class SafariCommandTest < Minitest::Test
  include SafariPlist

  FetchResult = PinboardTools::Metadata::FetchResult
  Page = PinboardTools::Metadata::Page
  ITEMS = [
    { url: "https://example.com/one", title: "One", preview: "First", added_at: Time.utc(2026, 1, 2, 3, 4, 5) },
    { url: "https://example.com/two", title: "Two", preview: "Second" }
  ].freeze

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "Bookmarks.plist")
    @backup_dir = File.join(@dir, "backups")
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def command(client:, items: ITEMS, fetch_results: {}, running: false, platform: "arm64-darwin25")
    build_bookmarks_plist(@path, items: items)
    PinboardTools::Commands::Safari.new(
      client: client, reading_list: PinboardTools::Safari::ReadingList.new(path: @path),
      fetcher: Fakes::Fetcher.new(fetch_results), backup_dir: @backup_dir, out: @out, err: @err,
      safari_running: -> { running }, platform: platform
    )
  end

  def remaining_urls
    PinboardTools::Safari::ReadingList.new(path: @path).items.map(&:url)
  end

  def test_adds_as_unread_private_without_replace
    client = Fakes::Client.new

    assert_equal 0, command(client: client).run
    first = client.adds.first

    assert_equal 2, client.adds.size
    assert first[:post].toread
    refute first[:post].shared
    assert_equal "2026-01-02T03:04:05Z", first[:post].time
    assert_equal ["One", "First", []], [first[:post].title, first[:post].description, first[:post].tags]
    refute first[:replace]
  end

  def test_blank_title_uses_page_title_then_url
    items = [{ url: "https://example.com/a", title: "" }, { url: "https://example.com/b", title: " " }]
    page = Page.new(title: "Fetched title", description: nil, keywords: [])
    results = { "https://example.com/a" => FetchResult.of(:ok, page: page),
                "https://example.com/b" => FetchResult.of(:dead, "HTTP 404") }
    client = Fakes::Client.new
    command(client: client, items: items, fetch_results: results).run

    assert_equal(["Fetched title", "https://example.com/b"], client.adds.map { |a| a[:post].title })
  end

  def test_skips_non_http_urls
    client = Fakes::Client.new
    command(client: client, items: [{ url: "file:///etc/hosts", title: "x" }]).run

    assert_empty client.adds
  end

  def test_without_clear_never_writes
    cmd = command(client: Fakes::Client.new)
    before = File.binread(@path)
    cmd.run

    assert_equal before, File.binread(@path)
    refute_path_exists @backup_dir
  end

  def test_clear_refuses_while_safari_running
    client = Fakes::Client.new

    assert_equal 1, command(client: client, running: true).run(clear: true)
    assert_includes @err.string, "Quit Safari before using --clear."
    assert_empty client.adds
  end

  def test_clear_backs_up_then_removes_added_and_existing
    client = Fakes::Client.new(add_results: { "https://example.com/two" => :exists })

    assert_equal 0, command(client: client).run(clear: true)
    assert_empty remaining_urls
    assert_equal 1, Dir.children(@backup_dir).size
    assert_includes @out.string, @backup_dir
    assert_includes @out.string, "iCloud"
  end

  def test_clear_keeps_failed_items
    error = PinboardTools::ApiError.new("Pinboard returned HTTP 500 for posts/add", api_method: "posts/add")
    client = Fakes::Client.new(add_results: { "https://example.com/two" => error })

    assert_equal 1, command(client: client).run(clear: true)
    assert_equal ["https://example.com/two"], remaining_urls
  end

  def test_reading_list_error_exits_one
    build_bookmarks_plist(@path, items: [], reading_list: false)
    cmd = PinboardTools::Commands::Safari.new(
      client: Fakes::Client.new, reading_list: PinboardTools::Safari::ReadingList.new(path: @path),
      fetcher: Fakes::Fetcher.new({}), backup_dir: @backup_dir, out: @out, err: @err,
      safari_running: -> { false }, platform: "arm64-darwin25"
    )

    assert_equal 1, cmd.run
    assert_includes @err.string, "No Reading List"
  end

  def test_non_macos_exits
    client = Fakes::Client.new

    assert_equal 1, command(client: client, platform: "x86_64-linux").run
    assert_includes @err.string, "The safari command needs macOS."
    assert_empty client.adds
  end
end
