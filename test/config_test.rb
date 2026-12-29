# frozen_string_literal: true

require "test_helper"
require "yaml"

class ConfigTest < Minitest::Test
  Config = PinboardTools::Config
  TOKEN = "testuser:0123456789ABCDEF"

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "pinboard_tools", "config.yml")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def write_yaml(hash, mode: 0o600)
    FileUtils.mkdir_p(File.dirname(@path))
    File.write(@path, hash.to_yaml)
    File.chmod(mode, @path)
  end

  def load_config(env = {}, warn_io = StringIO.new)
    Config.load(env: env, path: @path, warn_io: warn_io)
  end

  def test_env_token_wins
    write_yaml({ "pinboard_token" => "a:111" })

    assert_equal TOKEN, load_config("PINBOARD_TOKEN" => TOKEN).pinboard_token
  end

  def test_file_token_used_without_env
    write_yaml({ "pinboard_token" => TOKEN })

    assert_equal TOKEN, load_config.pinboard_token
  end

  def test_default_path_uses_xdg
    assert_equal "/x/pinboard_tools/config.yml", Config.default_path(env: { "XDG_CONFIG_HOME" => "/x" })
    assert Config.default_path(env: { "HOME" => "/h" }).end_with?(".config/pinboard_tools/config.yml")
  end

  def test_write_sets_modes
    path = Config.write(path: @path, token: TOKEN)

    assert_equal 0o600, File.stat(path).mode & 0o777
    assert_equal 0o700, File.stat(File.dirname(path)).mode & 0o777
    assert_equal TOKEN, YAML.safe_load_file(path)["pinboard_token"]
  end

  def test_write_rejects_bad_token
    assert_raises(PinboardTools::ConfigError) { Config.write(path: @path, token: "nocolon") }
    refute_path_exists @path
  end

  def test_missing_token_raises
    error = assert_raises(PinboardTools::ConfigError) { load_config }

    assert_includes error.message, "pinboard_tools init"
  end

  def test_old_config_raises
    write_yaml({ "pinboard_user" => "u", "pinboard_pass" => "p" })
    error = assert_raises(PinboardTools::ConfigError) { load_config }

    assert error.message.start_with?("Old pinboard_tools config found.")
  end

  def test_invalid_yaml_raises_config_error
    FileUtils.mkdir_p(File.dirname(@path))
    File.write(@path, "pinboard_token: [unclosed")
    File.chmod(0o600, @path)

    assert_raises(PinboardTools::ConfigError) { load_config }
  end

  def test_loose_mode_warns
    write_yaml({ "pinboard_token" => TOKEN }, mode: 0o644)
    warn_io = StringIO.new
    load_config({}, warn_io)

    assert_includes warn_io.string, @path
    assert_includes warn_io.string, "chmod 600"
  end

  def test_model_override
    env = { "PINBOARD_TOKEN" => TOKEN, "PINBOARD_TOOLS_MODEL" => "claude-x" }

    assert_equal "claude-x", load_config(env).anthropic_model
    assert_equal Config::DEFAULT_MODEL, load_config("PINBOARD_TOKEN" => TOKEN).anthropic_model
  end

  def test_model_from_file
    write_yaml({ "pinboard_token" => TOKEN, "anthropic_model" => "claude-file" })

    assert_equal "claude-file", load_config.anthropic_model
  end

  def test_inspect_redacts
    cfg = load_config("PINBOARD_TOKEN" => TOKEN)

    refute_includes cfg.inspect, "0123456789ABCDEF"
    refute_includes cfg.to_s, "0123456789ABCDEF"
    assert_equal "testuser", cfg.username
  end

  def test_valid_token
    assert Config.valid_token?(TOKEN)
    refute Config.valid_token?("nocolon")
    refute Config.valid_token?("a b:123")
  end

  def test_nil_token_invalid
    refute Config.valid_token?(nil)
  end
end
