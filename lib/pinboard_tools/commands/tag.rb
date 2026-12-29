# frozen_string_literal: true

module PinboardTools
  module Commands
    # Adds suggested tags and fills blank titles/descriptions from page
    # metadata. Reports dead links; never deletes anything.
    class Tag
      Summary = Data.define(:checked, :updated, :unchanged, :skipped, :dead, :failed, :dead_urls, :dry_run) do
        def exit_code
          failed.positive? ? 1 : 0
        end

        def to_s
          "Checked #{checked}, #{dry_run ? 'would update' : 'updated'} #{updated}, unchanged #{unchanged}, " \
            "skipped #{skipped}, dead #{dead}, failed #{failed}"
        end
      end

      def self.plan(post, page, suggestions)
        tags = TagRules.merge(existing: post.tags, additions: suggestions)
        title = blank_title?(post) && page&.title ? page.title : post.title
        description = post.description.to_s.strip.empty? && page&.description ? page.description : post.description
        planned = post.with(tags: tags, title: title, description: description)
        planned == post ? nil : planned
      end

      def self.blank_title?(post)
        title = post.title.to_s.strip
        title.empty? || title == post.url
      end

      def initialize(client:, fetcher:, suggester:, out:, err:, verbose: false)
        @client = client
        @fetcher = fetcher
        @suggester = suggester
        @out = out
        @err = err
        @verbose = verbose
      end

      def run(tag: nil, dry_run: false)
        @counts = Hash.new(0)
        @dead_urls = []
        @dry_run = dry_run
        posts = @client.all_posts(tag: tag)
        vocabulary = @client.tags
        each_post(posts) { |post| process(post, vocabulary) }
        finish
      end

      private

      def each_post(posts)
        posts.each do |post|
          yield post
          @counts[:checked] += 1
        end
      rescue Interrupt
        @err.puts "Interrupted; stopping."
      end

      def process(post, vocabulary)
        result = @fetcher.fetch(post.url)
        case result.status
        when :ok then handle_page(post, result.page, vocabulary)
        when :dead then record_dead(post)
        else record(:skipped, "skip #{post.url} (#{result.detail})")
        end
      end

      def handle_page(post, page, vocabulary)
        suggestions = @suggester.suggest(post: post, page: page, vocabulary: vocabulary)
        planned = self.class.plan(post, page, suggestions)
        return record(:unchanged, "ok #{post.url} (unchanged)") unless planned

        @dry_run ? print_plan(post, planned) : @client.add(planned, replace: true)
        record(:updated, "ok #{post.url}")
      rescue AuthError
        raise
      rescue ApiError => e
        @err.puts "fail #{post.url} (#{e.message})"
        record(:failed, nil)
      end

      def record(counter, line)
        @counts[counter] += 1
        @out.puts line if @verbose && line
      end

      def record_dead(post)
        @dead_urls << post.url
        record(:dead, "dead #{post.url}")
      end

      def print_plan(post, planned)
        added = planned.tags - post.tags
        line = [post.url, *added.map { |t| "+#{t}" }].join(" ").sub(" ", "  ")
        line += %(  title: "#{post.title}" -> "#{planned.title}") if planned.title != post.title
        line += "  description: filled" if planned.description != post.description
        @out.puts line
      end

      def finish
        summary = build_summary
        unless @dead_urls.empty?
          @out.puts "Dead links:"
          @dead_urls.each { |url| @out.puts "  #{url}" }
        end
        @out.puts summary
        summary
      end

      def build_summary
        Summary.new(checked: @counts[:checked], updated: @counts[:updated], unchanged: @counts[:unchanged],
                    skipped: @counts[:skipped], dead: @counts[:dead], failed: @counts[:failed],
                    dead_urls: @dead_urls.dup.freeze, dry_run: @dry_run)
      end
    end
  end
end
