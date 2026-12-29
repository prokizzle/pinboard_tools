# frozen_string_literal: true

require "test_helper"

class KeywordSuggesterTest < Minitest::Test
  Post = PinboardTools::Pinboard::Post
  Page = PinboardTools::Metadata::Page

  def post(url = "https://example.com/x")
    Post.new(url: url, title: "", description: "", tags: [], time: nil, shared: false, toread: false)
  end

  def page(title, description: nil, keywords: [])
    Page.new(title: title, description: description, keywords: keywords)
  end

  def suggest(title, vocabulary, url: "https://example.com/x", **page_opts)
    PinboardTools::Suggest::Keyword.new.suggest(post: post(url), page: page(title, **page_opts), vocabulary: vocabulary)
  end

  def test_matches_existing_tags_only
    assert_equal %w[ruby cli], suggest("Building a Ruby CLI with Thor", { "ruby" => 5, "cli" => 2, "python" => 9 })
  end

  def test_keeps_symbols_and_pairs
    vocab = { "node.js" => 1, "c++" => 1, "machine-learning" => 1 }

    assert_equal %w[c++ machine-learning node.js].sort,
                 suggest("Node.js and C++ for machine learning", vocab).sort
  end

  def test_matches_url_host_and_path
    vocab = { "rust" => 1, "async" => 1 }

    assert_equal %w[async rust], suggest(nil, vocab, url: "https://blog.example.com/posts/rust-async").sort
  end

  def test_uses_description_and_keywords
    vocab = { "testing" => 1, "Databases" => 1 }

    assert_equal %w[Databases testing],
                 suggest(nil, vocab, description: "All about databases", keywords: ["testing"]).sort
  end

  def test_score_then_count_then_alpha
    vocab = { "ruby" => 1, "cli" => 5, "alpha" => 5, "zeta" => 1 }
    title = "zeta zeta zeta alpha cli ruby"

    assert_equal %w[zeta alpha cli ruby], suggest(title, vocab)
  end

  def test_returns_at_most_five
    vocab = %w[aa bb cc dd ee ff gg].to_h { |t| [t, 1] }

    assert_equal 5, suggest("aa bb cc dd ee ff gg", vocab).size
  end

  def test_ignores_digits_and_stopwords
    assert_empty suggest("2024 the and", { "2024" => 1, "the" => 1, "and" => 1 })
  end

  def test_empty_vocabulary
    assert_empty suggest("Ruby things", {})
  end

  def test_nil_page_uses_url_only
    result = PinboardTools::Suggest::Keyword.new.suggest(post: post("https://example.com/ruby"), page: nil,
                                                         vocabulary: { "ruby" => 1 })

    assert_equal ["ruby"], result
  end

  def test_never_suggests_reserved_tags
    vocab = { "unread" => 5, "toread" => 4, "Unread" => 3, "inbox" => 2 }

    assert_equal ["inbox"], suggest("Clear your unread inbox toread", vocab)
  end
end
