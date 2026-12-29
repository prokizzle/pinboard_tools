# frozen_string_literal: true

require "test_helper"

class FallbackSuggesterTest < Minitest::Test
  class Failing
    attr_reader :calls

    def initialize
      @calls = 0
    end

    def suggest(**)
      @calls += 1
      raise PinboardTools::SuggestionError, "nope"
    end
  end

  class Fixed
    def initialize(tags)
      @tags = tags
    end

    def suggest(**)
      @tags
    end
  end

  def args
    { post: nil, page: nil, vocabulary: {} }
  end

  def test_uses_fallback_and_warns_once
    err = StringIO.new
    fallback = PinboardTools::Suggest::Fallback.new(primary: Failing.new, fallback: Fixed.new(["kw"]), warn_io: err)

    assert_equal ["kw"], fallback.suggest(**args)
    assert_equal ["kw"], fallback.suggest(**args)
    assert_equal 1, err.string.scan("AI tagging failed (PinboardTools::SuggestionError); using keyword matching.").size
  end

  def test_stops_calling_primary_after_three_failures
    primary = Failing.new
    fallback = PinboardTools::Suggest::Fallback.new(primary: primary, fallback: Fixed.new([]), warn_io: StringIO.new)
    5.times { fallback.suggest(**args) }

    assert_equal 3, primary.calls
  end

  def test_success_passes_through
    fallback = PinboardTools::Suggest::Fallback.new(primary: Fixed.new(["ai"]), fallback: Fixed.new(["kw"]),
                                                    warn_io: StringIO.new)

    assert_equal ["ai"], fallback.suggest(**args)
  end
end
