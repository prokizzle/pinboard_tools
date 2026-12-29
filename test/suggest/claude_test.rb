# frozen_string_literal: true

require "test_helper"
require "anthropic"
require "json"

class ClaudeSuggesterTest < Minitest::Test
  Post = PinboardTools::Pinboard::Post
  Page = PinboardTools::Metadata::Page
  ENDPOINT = "https://api.anthropic.com/v1/messages"

  def suggester
    client = Anthropic::Client.new(api_key: "sk-ant-test-placeholder", max_retries: 0)
    PinboardTools::Suggest::Claude.new(client: client, model: "claude-haiku-5-5")
  end

  def post
    Post.new(url: "https://example.com/thor", title: "Thor CLI guide", description: "PRIVATE NOTES TEXT",
             tags: [], time: nil, shared: false, toread: false)
  end

  def page
    Page.new(title: "Thor CLI guide", description: "How to build command line apps", keywords: [])
  end

  def stub_message(body = fixture("anthropic/message_tags.json"), status: 200)
    headers = { "Content-Type" => "application/json" }
    stub_request(:post, ENDPOINT).to_return(status: status, body: body, headers: headers)
  end

  def request_body
    body = nil
    assert_requested(:post, ENDPOINT) { |req| body = JSON.parse(req.body) }
    body
  end

  def test_parses_structured_tags
    stub_message

    assert_equal %w[ruby command-line], suggester.suggest(post: post, page: page, vocabulary: { "ruby" => 3 })
    body = request_body

    assert_equal "claude-haiku-5-5", body["model"]
    assert_equal "json_schema", body.dig("output_config", "format", "type")
    assert_equal 512, body["max_tokens"]
    refute body.key?("temperature")
  end

  def test_sends_only_allowed_fields
    stub_message
    vocab = (1..400).to_h { |i| ["tag#{i}", 1000 - i] }
    suggester.suggest(post: post, page: page, vocabulary: vocab)
    text = request_body.dig("messages", 0, "content").to_s

    assert_includes text, "https://example.com/thor"
    assert_includes text, "Thor CLI guide"
    assert_includes text, "How to build command line apps"
    refute_includes text, "PRIVATE NOTES TEXT"
    assert_includes text, "tag300"
    refute_includes text, "tag301"
  end

  def test_uses_vocabulary_spelling
    stub_message

    assert_equal %w[Ruby command-line], suggester.suggest(post: post, page: page, vocabulary: { "Ruby" => 3 })
  end

  def test_max_tokens_stop_raises
    body = JSON.parse(fixture("anthropic/message_tags.json")).merge("stop_reason" => "max_tokens")
    stub_message(JSON.generate(body))

    assert_raises(PinboardTools::SuggestionError) { suggester.suggest(post: post, page: page, vocabulary: {}) }
  end

  def test_unparsable_json_raises
    body = JSON.parse(fixture("anthropic/message_tags.json"))
    body["content"][0]["text"] = "not json"
    stub_message(JSON.generate(body))

    assert_raises(PinboardTools::SuggestionError) { suggester.suggest(post: post, page: page, vocabulary: {}) }
  end

  def test_api_error_raises
    stub_message('{"type":"error","error":{"type":"api_error","message":"boom"}}', status: 500)

    assert_raises(PinboardTools::SuggestionError) { suggester.suggest(post: post, page: page, vocabulary: {}) }
  end
end
