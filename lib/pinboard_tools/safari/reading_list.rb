# frozen_string_literal: true

require "cfpropertylist"
require "fileutils"

module PinboardTools
  module Safari
    Item = Data.define(:url, :title, :preview, :added_at)

    # Reads Safari's Bookmarks.plist, backs it up, and removes chosen
    # Reading List items. Writes binary plists via temp file + rename.
    class ReadingList
      DEFAULT_PATH = File.expand_path("~/Library/Safari/Bookmarks.plist")
      NODE_TITLE = "com.apple.ReadingList"
      PARSE_ERRORS = [CFFormatError, CFPlistError, NoMethodError, ArgumentError, TypeError, RangeError,
                      SystemCallError, IOError].freeze
      FDA_HINT = "Give your terminal Full Disk Access (System Settings > Privacy & Security > Full Disk Access)."

      attr_reader :path

      def initialize(path:)
        @path = path
      end

      def items
        reading_list_node(load_tree).fetch("Children", []).filter_map { |leaf| item_from(leaf) }
      end

      def backup_to(dir, now: Time.now)
        FileUtils.mkdir_p(dir, mode: 0o700)
        dest = File.join(dir, "Bookmarks-#{now.strftime('%Y%m%d-%H%M%S')}.plist")
        File.open(dest, File::WRONLY | File::CREAT | File::TRUNC, 0o600) { |f| f.write(read_bytes) }
        File.chmod(0o600, dest)
        dest
      end

      def remove(urls)
        targets = urls.to_set
        tree = load_tree
        node = reading_list_node(tree)
        children = node.fetch("Children", [])
        kept = children.reject { |leaf| targets.include?(leaf["URLString"]) }
        removed = children.size - kept.size
        return 0 if removed.zero?

        node["Children"] = kept
        write_tree(tree)
        removed
      end

      private

      def item_from(leaf)
        url = leaf["URLString"]
        return nil if url.to_s.empty?

        reading = leaf["ReadingList"] || {}
        Item.new(url: url, title: leaf.dig("URIDictionary", "title").to_s,
                 preview: reading["PreviewText"].to_s, added_at: reading["DateAdded"])
      end

      def reading_list_node(tree)
        node = Array(tree["Children"]).find { |child| child["Title"] == NODE_TITLE }
        raise Error, "No Reading List found in #{path}. Safari's bookmark format may have changed." unless node

        node
      end

      def load_tree
        list = CFPropertyList::List.new
        list.load_str(read_bytes)
        tree = CFPropertyList.native_types(list.value)
        raise Error, "Could not read #{path}: unexpected plist layout" unless tree.is_a?(Hash)

        tree
      rescue *PARSE_ERRORS => e
        raise Error, "Could not read #{path}: #{e.class}"
      end

      def read_bytes
        File.binread(path)
      rescue Errno::EPERM, Errno::EACCES
        raise Error, "Permission denied reading #{path}. #{FDA_HINT}"
      rescue Errno::ENOENT
        raise Error, "Safari bookmarks not found at #{path}"
      end

      def write_tree(tree)
        list = CFPropertyList::List.new
        list.value = CFPropertyList.guess(tree)
        tmp = "#{path}.pinboard_tools.tmp"
        list.save(tmp, CFPropertyList::List::FORMAT_BINARY)
        File.chmod(File.stat(path).mode & 0o777, tmp)
        File.rename(tmp, path)
      rescue Errno::EPERM, Errno::EACCES, IOError => e
        FileUtils.rm_f(tmp) if tmp
        raise Error, "Could not write #{path} (#{e.class}). #{FDA_HINT}"
      end
    end
  end
end
