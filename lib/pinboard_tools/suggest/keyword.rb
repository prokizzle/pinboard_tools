# frozen_string_literal: true

require "uri"

module PinboardTools
  module Suggest
    # Suggests tags already in the user's vocabulary that appear in the page
    # title, description, keywords or the URL. Never invents new tags and
    # never suggests Pinboard's reserved tags.
    class Keyword
      LIMIT = 5
      TOKEN = /[[:alnum:]][[:alnum:]+#.]*/
      STOP_WORDS = %w[
        a an and are as at be but by com do for from has have how i in is it its my net no not of on or org
        our so that the this to was we what when where which who why will with www you your
      ].to_set.freeze

      def suggest(post:, page:, vocabulary:)
        vocabulary = vocabulary.reject { |tag, _| TagRules::RESERVED.include?(tag.to_s.downcase) }
        return [] if vocabulary.empty?

        scores = score(tokens(text_for(post, page)), vocabulary)
        scores.keys.sort_by { |tag| [-scores[tag], -vocabulary[tag].to_i, tag] }.first(LIMIT)
      end

      private

      def text_for(post, page)
        parts = page ? [page.title, page.description, *page.keywords] : [post&.title]
        parts.concat(url_parts(post&.url))
        parts.compact.join(" ")
      end

      def url_parts(url)
        uri = URI.parse(url.to_s)
        [uri.host.to_s.tr(".", " "), uri.path.to_s.tr("/", " ")]
      rescue URI::InvalidURIError
        []
      end

      def tokens(text)
        text.downcase.scan(TOKEN).map { |t| t.sub(/\.+\z/, "") }
      end

      def score(tokens, vocabulary)
        by_key = vocabulary.keys.group_by { |tag| TagRules.key(tag) }
        scores = Hash.new(0)
        candidates(tokens).each do |candidate|
          by_key.fetch(TagRules.key(candidate), []).each { |tag| scores[tag] += 1 }
        end
        scores
      end

      def candidates(tokens)
        singles = tokens.select { |t| useful?(t) }
        pairs = tokens.each_cons(2).map(&:join)
        singles + pairs
      end

      def useful?(token)
        token.length >= 2 && !token.match?(/\A\d+\z/) && !STOP_WORDS.include?(token)
      end
    end
  end
end
