# frozen_string_literal: true

require "test_helper"

class MetadataFetcherTest < Minitest::Test
  Fetcher = PinboardTools::Metadata::Fetcher
  HTML = { "Content-Type" => "text/html; charset=utf-8" }.freeze

  def fetcher(**)
    Fetcher.new(**)
  end

  def test_ok_html
    stub_request(:get, "https://example.com/a").to_return(status: 200, body: fixture("html/og.html"), headers: HTML)
    result = fetcher.fetch("https://example.com/a")

    assert_equal :ok, result.status
    assert_equal "Building a Ruby CLI with Thor", result.page.title
    assert_requested(:get, "https://example.com/a", headers: { "User-Agent" => Fetcher::USER_AGENT })
  end

  def test_relative_redirect
    stub_request(:get, "https://example.com/a").to_return(status: 301, headers: { "Location" => "/b" })
    stub_request(:get, "https://example.com/b").to_return(status: 200, body: "<title>B</title>", headers: HTML)
    result = fetcher.fetch("https://example.com/a")

    assert_equal :ok, result.status
    assert_equal "B", result.page.title
  end

  def test_redirect_loop_is_error
    stub_request(:get, "https://example.com/a").to_return(status: 302, headers: { "Location" => "/b" })
    stub_request(:get, "https://example.com/b")
      .to_return(status: 302, headers: { "Location" => "https://example.com/a" })
    result = fetcher.fetch("https://example.com/a")

    assert_equal :error, result.status
    assert_equal "too many redirects", result.detail
    assert_operator WebMock::RequestRegistry.instance.requested_signatures.hash.values.sum, :<=, 6
  end

  def test_redirect_to_unsupported_scheme
    stub_request(:get, "https://example.com/a").to_return(status: 302, headers: { "Location" => "ftp://example.com/x" })

    assert_equal :unsupported, fetcher.fetch("https://example.com/a").status
  end

  def test_404_and_410_dead
    stub_request(:get, "https://example.com/404").to_return(status: 404)
    stub_request(:get, "https://example.com/410").to_return(status: 410)

    assert_equal :dead, fetcher.fetch("https://example.com/404").status
    assert_equal :dead, fetcher.fetch("https://example.com/410").status
  end

  def test_500_is_error
    stub_request(:get, "https://example.com/x").to_return(status: 500)
    result = fetcher.fetch("https://example.com/x")

    assert_equal :error, result.status
    assert_equal "HTTP 500", result.detail
  end

  def test_pdf_not_html
    stub_request(:get, "https://example.com/f.pdf")
      .to_return(status: 200, body: "%PDF", headers: { "Content-Type" => "application/pdf" })
    result = fetcher.fetch("https://example.com/f.pdf")

    assert_equal :not_html, result.status
    assert_equal "application/pdf", result.detail
  end

  def test_timeout_is_error
    stub_request(:get, "https://example.com/slow").to_timeout
    result = fetcher.fetch("https://example.com/slow")

    assert_equal :error, result.status
    assert_includes result.detail, "timeout"
  end

  def test_connection_refused_is_error
    stub_request(:get, "https://example.com/down").to_raise(Errno::ECONNREFUSED)

    assert_equal :error, fetcher.fetch("https://example.com/down").status
  end

  def test_body_cut_at_max_bytes
    body = "<title>T</title>#{'x' * 10_000}"
    stub_request(:get, "https://example.com/big").to_return(status: 200, body: body, headers: HTML)
    result = fetcher(max_bytes: 100).fetch("https://example.com/big")

    assert_equal :ok, result.status
    assert_equal "T", result.page.title
  end

  def test_body_cut_mid_tag_parses
    body = "<html><head><title>Cut</title><meta name=\"description\" content=\"abc"
    stub_request(:get, "https://example.com/cut").to_return(status: 200, body: body, headers: HTML)
    result = fetcher(max_bytes: 50).fetch("https://example.com/cut")

    assert_equal :ok, result.status
    assert_equal "Cut", result.page.title
  end

  def test_latin1_header_charset
    latin1 = { "Content-Type" => "text/html; charset=ISO-8859-1" }
    body = "<title>caf\xE9</title>".b
    stub_request(:get, "https://example.com/l1").to_return(status: 200, body: body, headers: latin1)

    assert_equal "café", fetcher.fetch("https://example.com/l1").page.title
  end

  def test_unsupported_scheme
    assert_equal :unsupported, fetcher.fetch("ftp://x").status
    assert_equal :unsupported, fetcher.fetch("javascript:alert(1)").status
    assert_equal :unsupported, fetcher.fetch("not a url").status
    assert_not_requested :any, /.*/
  end
end
