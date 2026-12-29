# frozen_string_literal: true

module PinboardTools
  module Pinboard
    # One Pinboard bookmark. `title` is Pinboard's "description" field and
    # `description` is Pinboard's "extended" field.
    Post = Data.define(:url, :title, :description, :tags, :time, :shared, :toread) do
      def self.from_api(hash)
        new(
          url: hash["href"].to_s,
          title: hash["description"].to_s,
          description: hash["extended"].to_s,
          tags: hash["tags"].to_s.split,
          time: hash["time"],
          shared: yes?(hash["shared"]),
          toread: yes?(hash["toread"])
        )
      end

      def self.yes?(value)
        [true, "yes", "1", 1].include?(value)
      end

      def to_add_params(replace: true)
        params = {
          "url" => url,
          "description" => title,
          "extended" => description,
          "tags" => tags.join(" "),
          "shared" => yes_no(shared),
          "toread" => yes_no(toread),
          "replace" => yes_no(replace)
        }
        params["dt"] = time if time && !time.empty?
        params
      end

      private

      def yes_no(value)
        value ? "yes" : "no"
      end
    end
  end
end
