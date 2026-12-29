# frozen_string_literal: true

require "test_helper"
require "support/safari_plist"

class ReadingListTest < Minitest::Test
  include SafariPlist

  ReadingList = PinboardTools::Safari::ReadingList
  ITEMS = [
    { url: "https://example.com/one", title: "One", preview: "First preview" },
    { url: "https://example.com/two", title: "Two", preview: "Second preview" }
  ].freeze

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "Bookmarks.plist")
  end

  def teardown
    FileUtils.chmod_R(0o700, @dir)
    FileUtils.remove_entry(@dir)
  end

  def test_reads_items
    build_bookmarks_plist(@path, items: ITEMS)
    items = ReadingList.new(path: @path).items

    assert_equal 2, items.size
    assert_equal "https://example.com/one", items.first.url
    assert_equal "One", items.first.title
    assert_equal "First preview", items.first.preview
    assert_kind_of Time, items.first.added_at
  end

  def test_missing_reading_list_raises
    build_bookmarks_plist(@path, items: [], reading_list: false)
    error = assert_raises(PinboardTools::Error) { ReadingList.new(path: @path).items }

    assert_includes error.message, @path
  end

  def test_missing_file_raises
    error = assert_raises(PinboardTools::Error) { ReadingList.new(path: @path).items }

    assert_includes error.message, @path
  end

  def test_corrupt_file_raises
    File.write(@path, "bplist00garbage")

    assert_raises(PinboardTools::Error) { ReadingList.new(path: @path).items }
  end

  def test_backup_copies_with_private_mode
    build_bookmarks_plist(@path, items: ITEMS)
    backup = ReadingList.new(path: @path).backup_to(File.join(@dir, "backups"), now: Time.new(2026, 12, 28, 9, 8, 7))

    assert_equal "Bookmarks-20261228-090807.plist", File.basename(backup)
    assert_equal File.binread(@path), File.binread(backup)
    assert_equal 0o600, File.stat(backup).mode & 0o777
  end

  def test_remove_only_given_urls_keeps_bookmarks_bar
    build_bookmarks_plist(@path, items: ITEMS)
    before = read_plist(@path)["Children"].first

    assert_equal 1, ReadingList.new(path: @path).remove(["https://example.com/one"])
    after = read_plist(@path)

    assert_equal ["https://example.com/two"], ReadingList.new(path: @path).items.map(&:url)
    assert_equal before, after["Children"].first
    assert_equal "bplist", File.binread(@path, 6)
    assert_kind_of CFPropertyList::Blob, after["Children"].last["Children"].first["Sync"]
  end

  def test_remove_nothing_does_not_write
    build_bookmarks_plist(@path, items: ITEMS)
    mtime = File.mtime(@path)

    assert_equal 0, ReadingList.new(path: @path).remove([])
    assert_equal mtime, File.mtime(@path)
  end

  def test_permission_error_wrapped
    skip "root can read anything" if Process.uid.zero?
    locked = File.join(@dir, "locked")
    FileUtils.mkdir_p(locked)
    path = build_bookmarks_plist(File.join(locked, "Bookmarks.plist"), items: ITEMS)
    File.chmod(0o000, locked)
    error = assert_raises(PinboardTools::Error) { ReadingList.new(path: path).items }

    assert_includes error.message, "Full Disk Access"
  end
end
