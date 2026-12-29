# frozen_string_literal: true

require "thor"

module PinboardTools
  # Thin Thor wiring: builds real collaborators and maps errors to exit codes
  # (0 ok, 1 failures or runtime error, 2 configuration error).
  class CLI < Thor
    class << self
      attr_writer :client_factory

      def client_factory
        @client_factory || ->(token) { Pinboard::Client.new(token: token) }
      end

      def exit_on_failure?
        true
      end
    end

    map "--version" => :version

    desc "init", "Save your Pinboard API token"
    def init
      finish do
        Commands::Init.new(config_path: Config.default_path, prompt: Commands::Init.terminal_prompt,
                           out: $stdout, err: $stderr, client_factory: self.class.client_factory).run
      end
    end

    desc "tag [TAG]", "Add tags and fill blank titles from page metadata (optionally only bookmarks tagged TAG)"
    method_option :dry_run, type: :boolean, default: false, desc: "Show planned changes without saving"
    method_option :ai, type: :boolean, default: false, desc: "Ask Claude for tags (needs ANTHROPIC_API_KEY)"
    method_option :verbose, type: :boolean, default: false, desc: "Print one line per bookmark"
    def tag(tag_name = nil)
      finish do
        config = Config.load
        command = Commands::Tag.new(client: client_for(config), fetcher: Metadata::Fetcher.new,
                                    suggester: suggester_for(config), out: $stdout, err: $stderr,
                                    verbose: options[:verbose])
        command.run(tag: tag_name, dry_run: options[:dry_run]).exit_code
      end
    end

    desc "safari", "Import the Safari Reading List as unread, private bookmarks (macOS)"
    method_option :clear, type: :boolean, default: false, desc: "Back up, then remove imported items from Safari"
    method_option :verbose, type: :boolean, default: false, desc: "Print one line per item"
    def safari
      finish do
        config = Config.load
        backup_dir = File.join(File.dirname(config.path), "backups")
        Commands::Safari.new(client: client_for(config),
                             reading_list: Safari::ReadingList.new(path: Safari::ReadingList::DEFAULT_PATH),
                             fetcher: Metadata::Fetcher.new, backup_dir: backup_dir,
                             out: $stdout, err: $stderr, verbose: options[:verbose]).run(clear: options[:clear])
      end
    end

    desc "version", "Print the version"
    def version
      $stdout.puts VERSION
    end

    private

    def finish
      code = begin
        yield
      rescue ConfigError => e
        report(e, 2)
      rescue Error => e
        report(e, 1)
      end
      exit(code) unless code.zero?
    end

    def report(error, code)
      warn error.message
      code
    end

    def client_for(config)
      self.class.client_factory.call(config.pinboard_token)
    end

    def suggester_for(config)
      keyword = Suggest::Keyword.new
      return keyword unless options[:ai]

      key = ENV.fetch("ANTHROPIC_API_KEY", "").strip
      if key.empty?
        warn "ANTHROPIC_API_KEY is not set; using keyword matching."
        return keyword
      end
      Suggest::Fallback.new(primary: Suggest::Claude.build(api_key: key, model: config.anthropic_model),
                            fallback: keyword, warn_io: $stderr)
    end
  end
end
