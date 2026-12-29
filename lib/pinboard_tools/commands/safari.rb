# frozen_string_literal: true

require "time"

module PinboardTools
  module Commands
    # Imports the Safari Reading List into Pinboard as unread, private
    # bookmarks. Clears the list only with --clear, after a backup, and only
    # for items that are safely in Pinboard.
    class Safari
      SCHEMES = %w[http https].freeze
      ICLOUD_NOTE = "Note: iCloud sync can bring items back if another device still has them in its Reading List."

      def initialize(client:, reading_list:, fetcher:, backup_dir:, out:, err:,
                     safari_running: -> { system("pgrep", "-x", "Safari", out: File::NULL) },
                     platform: RUBY_PLATFORM, verbose: false)
        @client = client
        @reading_list = reading_list
        @fetcher = fetcher
        @backup_dir = backup_dir
        @out = out
        @err = err
        @safari_running = safari_running
        @platform = platform
        @verbose = verbose
      end

      def run(clear: false)
        refusal = preflight(clear)
        return fail_with(refusal) if refusal

        @counts = Hash.new(0)
        safe = import(@reading_list.items)
        @out.puts summary
        clear_items(safe) if clear && safe
        @counts[:failed].positive? ? 1 : 0
      rescue AuthError
        raise
      rescue Error => e
        fail_with(e.message)
      end

      private

      def preflight(clear)
        return "The safari command needs macOS." unless @platform.match?(/darwin/)

        "Quit Safari before using --clear." if clear && @safari_running.call
      end

      # Returns the URLs now safe in Pinboard, or nil if interrupted.
      def import(items)
        items.filter_map { |item| import_one(item) }
      rescue Interrupt
        @err.puts "Interrupted; the Reading List was not changed."
        nil
      end

      def import_one(item)
        return record(:skipped, "skip #{item.url} (unsupported scheme)") unless http?(item.url)

        result = @client.add(build_post(item), replace: false)
        record(result == :exists ? :existing : :added, "ok #{item.url}")
        item.url
      rescue AuthError
        raise
      rescue ApiError => e
        @err.puts "fail #{item.url} (#{e.message})"
        record(:failed, nil)
      end

      def build_post(item)
        Pinboard::Post.new(url: item.url, title: title_for(item), description: item.preview.to_s, tags: [],
                           time: item.added_at&.utc&.iso8601, shared: false, toread: true)
      end

      def title_for(item)
        title = item.title.to_s.strip
        return title unless title.empty?

        result = @fetcher.fetch(item.url)
        page_title = result.page&.title if result.status == :ok
        page_title || item.url
      end

      def clear_items(urls)
        return @out.puts("Nothing to remove from the Reading List.") if urls.empty?

        backup = @reading_list.backup_to(@backup_dir)
        @out.puts "Backed up Safari bookmarks to #{backup}"
        removed = @reading_list.remove(urls)
        @out.puts "Removed #{removed} items from the Reading List."
        @out.puts ICLOUD_NOTE
      end

      def summary
        "Added #{@counts[:added]}, already saved #{@counts[:existing]}, skipped #{@counts[:skipped]}, " \
          "failed #{@counts[:failed]}"
      end

      def record(counter, line)
        @counts[counter] += 1
        @out.puts line if @verbose && line
        nil
      end

      def http?(url)
        SCHEMES.include?(URI.parse(url.to_s).scheme&.downcase)
      rescue URI::InvalidURIError
        false
      end

      def fail_with(message)
        @err.puts message
        1
      end
    end
  end
end
