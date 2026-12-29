# pinboard_tools

A command line tool that tidies your existing [Pinboard](https://pinboard.in) bookmarks and imports
the Safari Reading List.

- `tag` adds tags and fills blank titles and descriptions from each page's own metadata
  (OpenGraph, `<title>`, meta description). It lists dead links but never deletes them.
- `tag --ai` asks Claude for tags and prefers the tags you already use.
- `safari` adds every Reading List item to Pinboard as an unread, private bookmark. It changes
  the Reading List only when you ask, and only after a backup.

## What changed since 0.4

Version 1.0 is a rewrite.

- **No Embedly.** Page metadata comes straight from the page, for free.
- **No passwords.** pinboard_tools uses your Pinboard API token.
- **No automatic deletion.** 0.4 deleted bookmarks whose page returned 404. 1.0 only lists them
  under `Dead links:` so you can decide.
- **No silent Reading List wipe.** 0.4 replaced your Safari bookmarks file with a bundled copy.
  1.0 clears the Reading List only with `--clear`, after a backup, and only for items that are
  safely in Pinboard.
- `--dry-run` shows every planned change before anything is saved.

## Install

Needs Ruby 3.3 or newer.

    gem install pinboard_tools

## Setup

Copy your API token from <https://pinboard.in/settings/password>. It looks like `username:HEX`.

    pinboard_tools init

`init` asks for the token (input is hidden), checks it with Pinboard and saves it to
`~/.config/pinboard_tools/config.yml` (or `$XDG_CONFIG_HOME/pinboard_tools/config.yml`) with
file mode `0600`.

You can use an environment variable instead. It wins over the config file:

    export PINBOARD_TOKEN=testuser:0123456789ABCDEF   # placeholder, use your own token

## Usage

    pinboard_tools init
    pinboard_tools tag [TAG] [--dry-run] [--ai] [--verbose]
    pinboard_tools safari [--clear] [--verbose]
    pinboard_tools version

Exit codes: `0` success, `1` some bookmarks failed or a runtime error, `2` configuration error.

### Tagging

Preview first, then save:

    pinboard_tools tag ruby --dry-run
    pinboard_tools tag ruby

Without `TAG`, every bookmark is checked. For each bookmark, pinboard_tools:

- keeps every existing tag and adds up to 5 suggestions,
- replaces the title only when it is empty or just the URL,
- fills the description only when it is empty,
- keeps the date, the private/public flag and the unread flag unchanged.

The default suggester only picks tags you already use that appear in the page title,
description, keywords or URL. It never invents tags, and never suggests `unread` or `toread`.

Pages are fetched only from public addresses. A bookmark whose host, or any redirect along
the way, resolves to a loopback, private, link-local or unique-local address (for example
`127.0.0.1`, `10.0.0.0/8`, `169.254.169.254` or `fc00::/7`) is skipped, so a bookmarked page
cannot make pinboard_tools read an internal service. Pages too deeply nested or with too many
attributes for the HTML parser give no metadata instead of stopping the run.

Pinboard allows one API call every 3 seconds, so a large account takes a while. Press Ctrl-C to
stop; the summary is still printed and changes already saved stay saved.

### AI tagging

    export ANTHROPIC_API_KEY=sk-ant-test-placeholder   # placeholder, use your own key
    pinboard_tools tag --ai --dry-run

With `--ai`, Claude (`claude-haiku-5-5` by default; set `PINBOARD_TOOLS_MODEL` to change it)
suggests up to 5 tags per bookmark and strongly prefers your existing tags. If the API key is
missing or a request fails, pinboard_tools falls back to keyword matching and says so once.
The API key is read from the environment only and never written to disk.

**Privacy:** with `--ai`, each bookmark's URL, title and page description, plus the names of
your 300 most-used tags, are sent to Anthropic. Your notes and other bookmarks are not sent.
Without `--ai`, nothing leaves your machine except calls to Pinboard and to the bookmarked sites
themselves.

### Safari Reading List

    pinboard_tools safari           # import only, Safari is not touched
    pinboard_tools safari --clear   # import, back up, then remove imported items from Safari

Notes:

- macOS only. Your terminal needs **Full Disk Access** to read Safari's bookmarks
  (System Settings > Privacy & Security > Full Disk Access).
- Items are added as unread and private, without tags. Run `pinboard_tools tag` afterwards.
  Bookmarks that already exist in Pinboard are left unchanged.
- `--clear` refuses to run while Safari is open. Quit Safari first.
- Before changing anything, `--clear` copies `~/Library/Safari/Bookmarks.plist` to
  `~/.config/pinboard_tools/backups/Bookmarks-YYYYMMDD-HHMMSS.plist` and prints the path.
- Only items that reached Pinboard are removed. Failed items stay in the Reading List.
- iCloud sync can bring removed items back if another device still has them.

## Development

    bundle install
    bundle exec rake        # tests and RuboCop

Tests never touch the network: HTTP is stubbed with WebMock and fixtures are handwritten.

## License

MIT. See [LICENSE.txt](LICENSE.txt).
