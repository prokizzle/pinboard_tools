# frozen_string_literal: true

require "cfpropertylist"

# Builds a Safari-like binary Bookmarks.plist for tests.
module SafariPlist
  BAR_CHILD = {
    "WebBookmarkType" => "WebBookmarkTypeLeaf",
    "URLString" => "https://bar.example.com/",
    "URIDictionary" => { "title" => "Bar link" }
  }.freeze

  def reading_list_leaf(item)
    {
      "WebBookmarkType" => "WebBookmarkTypeLeaf",
      "URLString" => item.fetch(:url),
      "URIDictionary" => { "title" => item.fetch(:title, "") },
      "ReadingList" => {
        "PreviewText" => item.fetch(:preview, ""),
        "DateAdded" => item.fetch(:added_at, Time.utc(2026, 1, 2, 3, 4, 5))
      },
      "Sync" => CFPropertyList::Blob.new("\x00\x01binary".b)
    }
  end

  def bookmarks_tree(items:, reading_list: true)
    children = [{ "Title" => "BookmarksBar", "WebBookmarkType" => "WebBookmarkTypeList", "Children" => [BAR_CHILD] }]
    if reading_list
      children << { "Title" => "com.apple.ReadingList", "WebBookmarkType" => "WebBookmarkTypeList",
                    "Children" => items.map { |item| reading_list_leaf(item) } }
    end
    { "Title" => "", "WebBookmarkType" => "WebBookmarkTypeList", "Children" => children }
  end

  def build_bookmarks_plist(path, items:, reading_list: true)
    list = CFPropertyList::List.new
    list.value = CFPropertyList.guess(bookmarks_tree(items: items, reading_list: reading_list))
    list.save(path, CFPropertyList::List::FORMAT_BINARY)
    path
  end

  def read_plist(path)
    CFPropertyList.native_types(CFPropertyList::List.new(file: path).value)
  end
end
