# frozen_string_literal: true

require "fileutils"
require "yaml"

module PinboardTools
  Config = Data.define(:pinboard_token, :anthropic_model, :path) do
    def username
      pinboard_token.to_s.split(":", 2).first
    end

    def inspect
      "#<data PinboardTools::Config pinboard_token=[REDACTED] anthropic_model=#{anthropic_model.inspect} " \
        "path=#{path.inspect}>"
    end
    alias_method :to_s, :inspect
  end

  class Config
    DEFAULT_MODEL = "claude-haiku-5-5"
    TOKEN_FORMAT = /\A[^:\s]+:[A-Za-z0-9]+\z/
    OLD_KEYS = %w[pinboard_user pinboard_pass embedly_key].freeze
    TOKEN_URL = "https://pinboard.in/settings/password"
    MISSING_MESSAGE = "No Pinboard API token found. Run \"pinboard_tools init\" or set PINBOARD_TOKEN " \
                      "(get your token from #{TOKEN_URL}).".freeze
    OLD_MESSAGE = "Old pinboard_tools config found. Passwords are no longer used. " \
                  "Run \"pinboard_tools init\" and paste your API token from #{TOKEN_URL}".freeze

    class << self
      def default_path(env: ENV)
        base = env["XDG_CONFIG_HOME"].to_s
        base = File.join(env.fetch("HOME") { Dir.home }, ".config") if base.empty?
        File.join(base, "pinboard_tools", "config.yml")
      end

      def load(env: ENV, path: default_path(env:), warn_io: $stderr)
        data = read_file(path, warn_io)
        token = resolve_token(env, data)
        model = presence(env["PINBOARD_TOOLS_MODEL"]) || presence(data["anthropic_model"]) || DEFAULT_MODEL
        new(pinboard_token: token, anthropic_model: model, path: path)
      end

      def write(path:, token:)
        raise ConfigError, "The Pinboard token must look like username:TOKEN." unless valid_token?(token)

        dir = File.dirname(path)
        FileUtils.mkdir_p(dir, mode: 0o700)
        File.chmod(0o700, dir)
        tmp = "#{path}.tmp"
        File.open(tmp, File::WRONLY | File::CREAT | File::TRUNC, 0o600) do |f|
          f.write({ "pinboard_token" => token }.to_yaml)
        end
        File.rename(tmp, path)
        path
      end

      def valid_token?(token)
        token.is_a?(String) && TOKEN_FORMAT.match?(token)
      end

      private

      def resolve_token(env, data)
        token = presence(env["PINBOARD_TOKEN"]) || presence(data["pinboard_token"])
        raise ConfigError, OLD_MESSAGE if token.nil? && OLD_KEYS.any? { |k| data.key?(k) }
        raise ConfigError, MISSING_MESSAGE if token.nil?
        raise ConfigError, "The Pinboard token must look like username:TOKEN." unless valid_token?(token)

        token
      end

      def read_file(path, warn_io)
        return {} unless File.file?(path)

        warn_loose_mode(path, warn_io)
        data = YAML.safe_load_file(path, permitted_classes: [])
        data.is_a?(Hash) ? data : {}
      rescue Psych::Exception => e
        raise ConfigError, "Could not read #{path}: #{e.class}"
      end

      def warn_loose_mode(path, warn_io)
        return if File.stat(path).mode.nobits?(0o077)

        warn_io.puts "Warning: #{path} is readable by other users. Run: chmod 600 #{path}"
      end

      def presence(value)
        str = value.to_s.strip
        str.empty? ? nil : str
      end
    end
  end
end
