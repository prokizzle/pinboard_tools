# frozen_string_literal: true

require "test_helper"

class MetadataParserTest < Minitest::Test
  Parser = PinboardTools::Metadata::Parser
  Page = PinboardTools::Metadata::Page

  def test_prefers_open_graph
    page = Parser.parse(fixture("html/og.html"))

    assert_equal "Building a Ruby CLI with Thor", page.title
    assert_equal "A walk through command line tools in Ruby.", page.description
    assert_equal %w[Ruby CLI testing tools], page.keywords
  end

  def test_falls_back_to_title_and_meta
    page = Parser.parse(fixture("html/plain.html"))

    assert_equal "Plain Page", page.title
    assert_equal "Only a plain meta description.", page.description
    assert_empty page.keywords
  end

  def test_twitter_fallbacks
    html = '<meta name="twitter:title" content="TT"><meta name="twitter:description" content="TD">'
    page = Parser.parse(html)

    assert_equal "TT", page.title
    assert_equal "TD", page.description
  end

  def test_collapses_whitespace_and_entities
    assert_equal "A & B", Parser.parse("<title>  A &amp;\n B </title>").title
  end

  def test_parse_without_head
    assert_equal Page.new(title: nil, description: nil, keywords: []), Parser.parse("<p>hi")
  end

  def test_parse_empty_and_nil
    assert_nil Parser.parse("").title
    assert_nil Parser.parse(nil).title
  end

  def test_truncates_title
    assert_equal 255, Parser.parse("<title>#{'x' * 300}</title>").title.length
  end

  def test_truncates_description
    html = "<meta name=\"description\" content=\"#{'d' * 70_000}\">"

    assert_equal 65_536, Parser.parse(html).description.length
  end

  def test_latin1_charset
    assert_equal "café", Parser.parse("<title>caf\xE9</title>".b, encoding: "ISO-8859-1").title
  end

  def test_unknown_charset_does_not_raise
    assert_equal "ok", Parser.parse("<title>ok</title>", encoding: "no-such-charset").title
  end

  def test_blank_og_title_falls_through
    html = '<meta property="og:title" content="  "><title>Real</title>'

    assert_equal "Real", Parser.parse(html).title
  end

  def test_too_deep_document_returns_empty_page
    html = "<title>Deep</title>#{'<div>' * 1000}"

    assert_equal Page.empty, Parser.parse(html)
  end

  def test_too_many_attributes_returns_empty_page
    attributes = (1..500).map { |i| "data-a#{i}=\"x\"" }.join(" ")

    assert_equal Page.empty, Parser.parse("<title>Wide</title><p #{attributes}>hi</p>")
  end
end
