# frozen_string_literal: true

module PinboardTools
  module Metadata
    Page = Data.define(:title, :description, :keywords) do
      def self.empty
        new(title: nil, description: nil, keywords: [])
      end
    end
  end
end
