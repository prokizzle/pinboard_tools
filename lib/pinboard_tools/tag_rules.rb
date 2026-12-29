# frozen_string_literal: true

module PinboardTools
  # Shared rules for Pinboard tags: no whitespace, no commas, max 255 chars.
  module TagRules
    module_function

    RESERVED = %w[unread toread].freeze
    MAX_LENGTH = 255
    MAX_TAGS = 100
    DEFAULT_LIMIT = 5

    def normalize(tag)
      str = tag.to_s.strip.gsub(/[\s,]+/, "-").squeeze("-").gsub(/\A-+|-+\z/, "")
      str = str[0, MAX_LENGTH]
      str.empty? ? nil : str
    end

    def key(tag)
      tag.to_s.downcase.delete("-_")
    end

    def clean_suggestions(suggestions, vocabulary:, limit: DEFAULT_LIMIT)
      by_key = vocabulary.keys.to_h { |name| [key(name), name] }
      cleaned = suggestions.filter_map { |raw| clean_one(raw, by_key) }
      cleaned.uniq { |tag| key(tag) }.first(limit)
    end

    def merge(existing:, additions:, max: MAX_TAGS)
      seen = existing.to_h { |tag| [tag.downcase, true] }
      fresh = additions.reject { |tag| seen[tag.downcase] }.uniq(&:downcase)
      (existing + fresh).first(max)
    end

    def clean_one(raw, by_key)
      return nil if raw.nil?

      match = by_key[key(raw.to_s.strip)]
      tag = match || normalize(raw.to_s.downcase.sub(/\A\.+/, ""))
      return nil if tag.nil? || RESERVED.include?(tag.downcase)

      tag
    end
    private_class_method :clean_one
  end
end
