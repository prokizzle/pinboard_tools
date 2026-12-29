# frozen_string_literal: true

require "test_helper"
require "support/fakes"

class TagCommandTest < Minitest::Test
  Post = PinboardTools::Pinboard::Post
  Page = PinboardTools::Metadata::Page
  FetchResult = PinboardTools::Metadata::FetchResult
  Tag = PinboardTools::Commands::Tag

  def post(url, title: "Title", description: "notes", tags: %w[existing])
    Post.new(url: url, title: title, description: description, tags: tags,
             time: "2026-01-02T03:04:05Z", shared: false, toread: true)
  end

  def ok(title: "Page title", description: "Page description")
    FetchResult.of(:ok, page: Page.new(title: title, description: description, keywords: []))
  end

  def run_tag(posts:, results:, suggestions: ["ruby"], dry_run: false, client: nil, verbose: false)
    @out = StringIO.new
    @err = StringIO.new
    @client = client || Fakes::Client.new(posts: posts, tags: { "ruby" => 1 })
    command = Tag.new(client: @client, fetcher: Fakes::Fetcher.new(results),
                      suggester: Fakes::Suggester.new(suggestions), out: @out, err: @err, verbose: verbose)
    command.run(dry_run: dry_run)
  end

  def test_plan_merges_tags_and_fills_blanks
    original = post("https://example.com/a", title: "https://example.com/a", description: "")
    planned = Tag.plan(original, ok.page, %w[ruby existing])

    assert_equal "Page title", planned.title
    assert_equal "Page description", planned.description
    assert_equal %w[existing ruby], planned.tags
    assert_equal original.time, planned.time
    assert_equal original.toread, planned.toread
  end

  def test_plan_keeps_existing_title_and_returns_nil_when_unchanged
    original = post("https://example.com/a")

    assert_nil Tag.plan(original, ok.page, ["Existing"])
    assert_equal "Title", Tag.plan(original, ok.page, ["new"]).title
  end

  def test_dry_run_makes_no_writes
    summary = run_tag(posts: [post("https://example.com/a")], results: { "https://example.com/a" => ok },
                      dry_run: true)

    assert_empty @client.adds
    assert_includes @out.string, "https://example.com/a  +ruby"
    assert_includes @out.string, "would update 1"
    assert summary.dry_run
  end

  def test_dry_run_shows_title_change
    original = post("https://example.com/a", title: "https://example.com/a")
    run_tag(posts: [original], results: { "https://example.com/a" => ok }, dry_run: true)

    assert_includes @out.string, 'title: "https://example.com/a" -> "Page title"'
  end

  def test_writes_changed_posts_only
    posts = [post("https://example.com/a"), post("https://example.com/b", tags: %w[ruby])]
    results = { "https://example.com/a" => ok, "https://example.com/b" => ok }
    summary = run_tag(posts: posts, results: results)

    assert_equal(["https://example.com/a"], @client.adds.map { |a| a[:post].url })
    assert(@client.adds.all? { |a| a[:replace] })
    assert_equal 1, summary.updated
    assert_equal 1, summary.unchanged
  end

  def test_dead_links_reported_not_deleted
    summary = run_tag(posts: [post("https://example.com/gone")],
                      results: { "https://example.com/gone" => FetchResult.of(:dead, "HTTP 404") })

    assert_equal 1, summary.dead
    assert_equal ["https://example.com/gone"], summary.dead_urls
    assert_includes @out.string, "Dead links:"
    assert_includes @out.string, "https://example.com/gone"
    refute_respond_to @client, :delete
  end

  def test_not_html_skipped
    summary = run_tag(posts: [post("https://example.com/f.pdf")],
                      results: { "https://example.com/f.pdf" => FetchResult.of(:not_html, "application/pdf") })

    assert_equal 1, summary.skipped
    assert_empty @client.adds
  end

  def test_verbose_prints_per_bookmark_lines
    results = { "https://example.com/f.pdf" => FetchResult.of(:not_html, "application/pdf") }
    run_tag(posts: [post("https://example.com/f.pdf")], results: results, verbose: true)

    assert_includes @out.string, "skip https://example.com/f.pdf (application/pdf)"
  end

  def test_api_error_counts_failed_and_continues
    error = PinboardTools::ApiError.new("Pinboard returned HTTP 500 for posts/add", api_method: "posts/add")
    posts = [post("https://example.com/a"), post("https://example.com/b")]
    client = Fakes::Client.new(posts: posts, tags: {}, add_results: { "https://example.com/a" => error })
    summary = run_tag(posts: posts, results: { "https://example.com/a" => ok, "https://example.com/b" => ok },
                      client: client)

    assert_equal 1, summary.failed
    assert_equal(["https://example.com/b"], client.adds.map { |a| a[:post].url })
    assert_equal 1, summary.exit_code
    assert_includes @err.string, "posts/add"
  end

  def test_interrupt_prints_summary
    posts = [post("https://example.com/a"), post("https://example.com/b")]
    summary = run_tag(posts: posts, results: { "https://example.com/a" => ok, "https://example.com/b" => :interrupt })

    assert_includes @out.string, "Checked 1"
    assert_equal 1, summary.checked
  end

  def test_summary_string
    summary = Tag::Summary.new(checked: 3, updated: 1, unchanged: 1, skipped: 0, dead: 1, failed: 0,
                               dead_urls: ["x"], dry_run: false)

    assert_equal "Checked 3, updated 1, unchanged 1, skipped 0, dead 1, failed 0", summary.to_s
    assert_equal 0, summary.exit_code
    assert_equal "Checked 3, would update 1, unchanged 1, skipped 0, dead 1, failed 0",
                 summary.with(dry_run: true).to_s
  end

  def test_passes_tag_filter
    client = Fakes::Client.new(posts: [], tags: {})
    Tag.new(client: client, fetcher: Fakes::Fetcher.new({}), suggester: Fakes::Suggester.new([]),
            out: StringIO.new, err: StringIO.new).run(tag: "ruby")

    assert_equal({ tag: "ruby" }, client.all_posts_args)
  end
end
