# frozen_string_literal: true

require "nokogiri"

module PinboardTools
  module Metadata
    # Turns an HTML string into a Page. Never raises on malformed input.
    module Parser
      module_function

      TITLE_MAX = 255
      DESCRIPTION_MAX = 65_536

      def parse(html, encoding: nil)
        return Page.empty if html.nil? || html.empty?

        doc = load_document(html, encoding)
        Page.new(
          title: truncate(first_present(meta(doc, "og:title"), meta(doc, "twitter:title"), title_text(doc)),
                          TITLE_MAX),
          description: truncate(first_present(meta(doc, "og:description"), meta(doc, "description"),
                                              meta(doc, "twitter:description")), DESCRIPTION_MAX),
          keywords: keywords(doc)
        )
      end

      def load_document(html, encoding)
        Nokogiri::HTML5(html, encoding: encoding)
      rescue ArgumentError, EncodingError
        Nokogiri::HTML5(html.dup.force_encoding(Encoding::BINARY))
      end

      def meta(doc, name)
        node = doc.css("meta").find do |m|
          [m["property"], m["name"]].compact.any? { |v| v.casecmp?(name) } && !clean(m["content"]).nil?
        end
        node && clean(node["content"])
      end

      def title_text(doc)
        node = doc.at_css("title")
        node && clean(node.text)
      end

      def keywords(doc)
        from_meta = contents(doc, "name", "keywords").flat_map { |c| c.split(",") }
        (from_meta + contents(doc, "property", "article:tag")).filter_map { |k| clean(k) }.uniq
      end

      def contents(doc, attribute, value)
        doc.css("meta").select { |m| m[attribute].to_s.casecmp?(value) }.map { |m| m["content"].to_s }
      end

      def clean(text)
        str = text.to_s.scrub("").gsub(/[[:space:]]+/, " ").strip
        str.empty? ? nil : str
      end

      def first_present(*values)
        values.find { |v| !v.nil? }
      end

      def truncate(text, max)
        text && text[0, max]
      end
    end
  end
end
