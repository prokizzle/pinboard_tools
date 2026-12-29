# frozen_string_literal: true

require "json"

module PinboardTools
  module Suggest
    # Asks Claude for tags. Sends only the bookmark URL, title, page
    # description and the 300 most-used tag names.
    class Claude
      VOCAB_LIMIT = 300
      MAX_TOKENS = 512
      SYSTEM_PROMPT = "You tag bookmarks for a Pinboard account. Reply with up to 5 tags. " \
                      "Strongly prefer tags from the existing vocabulary. Suggest a new tag only when none fits. " \
                      "Use lowercase and hyphens instead of spaces."
      SCHEMA = {
        type: "object",
        properties: { tags: { type: "array", items: { type: "string" } } },
        required: ["tags"],
        additionalProperties: false
      }.freeze

      def self.build(api_key:, model:)
        require "anthropic"
        new(client: Anthropic::Client.new(api_key: api_key, max_retries: 2, timeout: 30), model: model)
      end

      def initialize(client:, model:)
        @client = client
        @model = model
      end

      def inspect
        "#<#{self.class.name} model=#{@model}>"
      end

      def suggest(post:, page:, vocabulary:)
        message = create_message(user_message(post, page, vocabulary))
        TagRules.clean_suggestions(extract_tags(message), vocabulary: vocabulary)
      rescue Anthropic::Errors::APIError, JSON::ParserError => e
        raise SuggestionError, "Claude request failed (#{e.class})"
      end

      private

      def create_message(content)
        @client.messages.create(
          model: @model,
          max_tokens: MAX_TOKENS,
          system_: SYSTEM_PROMPT,
          messages: [{ role: "user", content: content }],
          output_config: { format_: { type: :json_schema, schema: SCHEMA } }
        )
      end

      def extract_tags(message)
        stop = message.stop_reason.to_s
        raise SuggestionError, "Claude stopped early (#{stop})" unless stop == "end_turn"

        tags = JSON.parse(first_text(message))["tags"]
        raise SuggestionError, "Claude returned no tags array" unless tags.is_a?(Array)

        tags.map(&:to_s)
      end

      def first_text(message)
        block = Array(message.content).find { |b| b.type.to_s == "text" }
        raise SuggestionError, "Claude returned no text" unless block

        block.text.to_s
      end

      def user_message(post, page, vocabulary)
        [
          "URL: #{post.url}",
          "Title: #{title_for(post, page)}",
          "Description: #{page&.description}",
          "Existing tags: #{top_tags(vocabulary).join(', ')}"
        ].join("\n")
      end

      def title_for(post, page)
        title = post.title.to_s.strip
        title.empty? || title == post.url ? page&.title.to_s : title
      end

      def top_tags(vocabulary)
        vocabulary.sort_by { |name, count| [-count.to_i, name] }.first(VOCAB_LIMIT).map(&:first)
      end
    end
  end
end
