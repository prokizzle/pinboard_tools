# frozen_string_literal: true

require "test_helper"

class TagRulesTest < Minitest::Test
  TagRules = PinboardTools::TagRules

  def test_normalize_whitespace_and_commas
    assert_equal "machine-learning", TagRules.normalize("  machine  learning ")
    assert_equal "a-b", TagRules.normalize("a,,b")
  end

  def test_normalize_empty_is_nil
    assert_nil TagRules.normalize(" - ")
    assert_nil TagRules.normalize("")
  end

  def test_normalize_truncates
    assert_equal 255, TagRules.normalize("x" * 300).length
  end

  def test_normalize_keeps_symbols_and_unicode
    assert_equal "c++", TagRules.normalize("c++")
    assert_equal "café", TagRules.normalize("café")
  end

  def test_key
    assert_equal "machinelearning", TagRules.key("Machine_Learning")
    assert_equal "machinelearning", TagRules.key("machine-learning")
  end

  def test_clean_suggestions_uses_vocabulary_spelling
    vocab = { "Ruby" => 9, "machine_learning" => 2 }
    input = ["ruby", "Machine-Learning", "New Tag", ".secret", "unread", "ruby"]

    assert_equal %w[Ruby machine_learning new-tag secret],
                 TagRules.clean_suggestions(input, vocabulary: vocab)
  end

  def test_clean_suggestions_limit
    assert_equal 3, TagRules.clean_suggestions(%w[a b c d], vocabulary: {}, limit: 3).size
    assert_equal 5, TagRules.clean_suggestions(%w[a b c d e f g], vocabulary: {}).size
  end

  def test_clean_suggestions_drops_toread_and_blank
    assert_empty TagRules.clean_suggestions(["toread", "TOREAD", " ", nil], vocabulary: {})
  end

  def test_merge_keeps_existing_first
    assert_equal %w[a B c], TagRules.merge(existing: %w[a B], additions: %w[b c])
  end

  def test_merge_caps_at_max
    assert_equal 100, TagRules.merge(existing: (1..99).map { |i| "t#{i}" }, additions: %w[x y]).size
  end
end
