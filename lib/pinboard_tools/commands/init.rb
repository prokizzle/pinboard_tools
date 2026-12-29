# frozen_string_literal: true

module PinboardTools
  module Commands
    # Asks for a Pinboard API token, verifies it, and saves it with mode 0600.
    class Init
      PROMPT = "Pinboard API token (from https://pinboard.in/settings/password): "
      MALFORMED = "That does not look like a Pinboard API token (username:TOKEN)."

      def self.terminal_prompt(input: $stdin, output: $stdout)
        lambda do
          output.print PROMPT
          token = input.tty? ? read_hidden(input) : input.gets
          output.puts
          token
        end
      end

      def self.read_hidden(input)
        require "io/console"
        input.noecho(&:gets)
      end

      def initialize(config_path:, prompt:, out:, err:, client_factory: ->(token) { Pinboard::Client.new(token:) })
        @config_path = config_path
        @prompt = prompt
        @out = out
        @err = err
        @client_factory = client_factory
      end

      def run
        token = @prompt.call.to_s.strip
        return fail_with(MALFORMED, 2) unless Config.valid_token?(token)

        username = @client_factory.call(token).verify_token
        path = Config.write(path: @config_path, token: token)
        @out.puts "Saved token for #{username} to #{path}"
        0
      rescue AuthError
        fail_with("Pinboard rejected that token.", 2)
      rescue Error => e
        fail_with(e.message, 1)
      end

      private

      def fail_with(message, code)
        @err.puts message
        code
      end
    end
  end
end
