# frozen_string_literal: true

module Fakes
  # Records add calls; returns canned posts and tags. Has no delete method.
  class Client
    attr_reader :adds, :all_posts_args, :tags

    def initialize(posts: [], tags: {}, add_results: {})
      @posts = posts
      @tags = tags
      @add_results = add_results
      @adds = []
    end

    def all_posts(tag: nil)
      @all_posts_args = { tag: tag }
      @posts
    end

    def add(post, replace: true)
      result = @add_results.fetch(post.url, :done)
      raise result if result.is_a?(Exception)

      @adds << { post: post, replace: replace }
      result
    end
  end

  # Returns a canned FetchResult per URL; a value of :interrupt raises Interrupt.
  class Fetcher
    attr_reader :fetched

    def initialize(results)
      @results = results
      @fetched = []
    end

    def fetch(url)
      @fetched << url
      result = @results.fetch(url)
      raise Interrupt if result == :interrupt

      result
    end
  end

  class Suggester
    def initialize(tags)
      @tags = tags
    end

    def suggest(post:, page:, vocabulary:)
      _ = [post, page, vocabulary]
      @tags
    end
  end
end
