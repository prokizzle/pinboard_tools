# pinboard_tools 1.0 Design

Date: 2026-12-28
Branch: `v1`
Status: approved design, ready for implementation plan

## Summary

`pinboard_tools` is a 2014 Ruby CLI that re-tags Pinboard bookmarks and imports
the Safari Reading List. It depends on dead services (the Embedly API), logs in
with a Pinboard password, shells out to `plutil | grep | sed` to read Safari, and
replaces the Reading List by copying a bundled `lib/Bookmarks.plist` over the
user's own file. Version 1.0.0 keeps the gem name, the MIT license and the git
history, and rewrites the internals:

1. Pinboard API token auth. No passwords.
2. Free on-page metadata (OpenGraph, `<title>`, meta description) instead of Embedly.
3. `tag [TAG]` gains `--dry-run` and `--ai`. `--ai` asks Claude for tags and
   prefers the user's existing tags. Without an API key it falls back to keyword
   matching against existing tags.
4. `safari` reads the Reading List with a real plist parser, adds items as
   unread, and clears the list only with `--clear`, after a backup.
5. Tests with fixtures, GitHub Actions CI, an honest README, a CHANGELOG.

## Non-goals

- No deletion of bookmarks. 0.4 deleted any bookmark whose page returned 404;
  1.0 reports dead links and never deletes. Deletion belongs to the separate
  `pinboard-mcp` project, behind confirmation.
- No tag rename/merge commands in the gem (also `pinboard-mcp`).
- No Windows or Linux Safari support. `safari` is macOS only; other commands
  run anywhere Ruby 3.3+ runs.
- No publishing. Nothing in this work pushes to GitHub or RubyGems.

## Research notes (checked 2026-12-28)

Versions from rubygems.org:

| Gem | Latest | Use | Notes |
|---|---|---|---|
| nokogiri | 1.20.0 | runtime | requires Ruby >= 3.3 |
| CFPropertyList | 4.0.0 | runtime | reads and writes binary plists; Ruby >= 3.2 |
| plist | 3.7.3 | rejected | XML plists only; Safari's `Bookmarks.plist` is binary |
| anthropic | 2.25.0 | runtime | official SDK, Ruby >= 3.2, uses `net/http` (WebMock can stub it), default 2 retries, API version `2026-10-21` |
| thor | 1.5.0 | runtime | replaces docopt 0.6.1 (unmaintained) |
| pinboard | 2026.2.0 | rejected | thin wrapper; we need throttling, 429 backoff and JSON, so a 150-line `Net::HTTP` client is simpler |
| minitest | 6.1.0 | dev | `minitest/mock` moved out in 6.x; tests use injected fakes, not mocks |
| webmock | 6.0.0 | dev | blocks all real HTTP in tests |
| rubocop | 1.93.0 | dev | with rubocop-minitest 0.42.0, rubocop-rake 0.7.1 |
| rake | 13.4.2 | dev | |

Dropped dependencies: `pinboard`, `embedly`, `nokogiri-plist`, `docopt`,
`highline`, `progress_bar`.

Pinboard API v1 (pinboard.in/api):

- Base `https://api.pinboard.in/v1/`, all methods GET, `auth_token=user:TOKEN`,
  `format=json`.
- Rate limits: one call per user every 3 seconds; `posts/all` once every
  5 minutes. On HTTP 429, back off by doubling the interval.
- `posts/add`: `url`, `description` (title, max 255 chars), `extended`
  (max 65536 chars), `tags` (space separated, max 100), `dt`, `replace`
  (default yes), `shared`, `toread`. Re-adding a bookmark replaces every field,
  so the client must resend `dt`, `shared`, `toread` and `extended`.
- Tags: max 255 chars, no whitespace, no commas. A leading `.` makes a tag private.
- `posts/all` accepts at most 3 `tag` filters (intersection).
- `tags/get` returns tag counts. `user/api_token` returns the token suffix and
  is a cheap way to verify a token.
- The page documents XML and says JSON is "their JSON equivalents". The JSON
  shapes used for fixtures (below) follow the widely used responses; the
  client parses counts and flags defensively (`"12"` or `12`, `"yes"`/`"no"`).

Anthropic Messages API (platform.claude.com docs):

- Model `claude-haiku-5-5` exists (released 2026-10-07, active), built for
  classification and extraction. It supports structured outputs.
- Structured outputs: `output_config: { format: { type: "json_schema", schema: {...} } }`,
  every object needs `additionalProperties: false`. The JSON arrives in the
  first `text` content block. Parse it only when `stop_reason` is `end_turn`.
- Omit `temperature`, `top_p`, `top_k` on Haiku 5.5.
- SDK: `Anthropic::Client.new(api_key:, max_retries:, timeout:)`; errors are
  subclasses of `Anthropic::Errors::APIError`.

## User-facing behavior

### Commands

```
pinboard_tools init
pinboard_tools tag [TAG] [--dry-run] [--ai] [--verbose]
pinboard_tools safari [--clear] [--verbose]
pinboard_tools version
```

Exit codes: `0` success, `1` finished with some per-bookmark failures or a
runtime error, `2` configuration error (missing or invalid token, bad config file).

### Configuration

- Token lookup order: `PINBOARD_TOKEN` env var, then the config file.
- Config file: `$XDG_CONFIG_HOME/pinboard_tools/config.yml`, defaulting to
  `~/.config/pinboard_tools/config.yml`.
- Keys: `pinboard_token` (string, `username:HEX`), `anthropic_model` (optional,
  default `claude-haiku-5-5`). Env `PINBOARD_TOOLS_MODEL` overrides the file.
- `ANTHROPIC_API_KEY` comes only from the environment. It is never written to disk.
- The file is written atomically (temp file + rename), file mode `0600`,
  directory mode `0700`. On load, if the file is group- or world-readable,
  print a warning to stderr naming the path and `chmod 600`.
- A config file containing the 0.4 keys (`pinboard_user`, `pinboard_pass`,
  `embedly_key`) and no `pinboard_token` is a configuration error with the
  message: `Old pinboard_tools config found. Passwords are no longer used. Run "pinboard_tools init" and paste your API token from https://pinboard.in/settings/password`.
- Token format check: `/\A[^:\s]+:[A-Za-z0-9]+\z/`.
- No secret is ever printed. Error messages from the Pinboard client show the
  method path (for example `posts/add`), never the request URL with the token.

### `init`

Prompts `Pinboard API token (from https://pinboard.in/settings/password): `
with echo off (`io/console` `noecho`). Rejects malformed tokens. Verifies the
token with `user/api_token`. On success writes the config file and prints
`Saved token for <username> to <path>`. On HTTP 401 prints
`Pinboard rejected that token.` and exits 2 without writing.

### `tag [TAG]`

1. Fetch bookmarks: `posts/all` (filtered by `TAG` when given) and the tag
   vocabulary with `tags/get`.
2. For each bookmark, fetch page metadata (see Metadata).
3. Suggest up to 5 tags (see Tag suggestion).
4. Compute the new bookmark:
   - Tags: existing tags, then new suggestions not already present
     (case-insensitive compare), capped at 100. Existing tags are never removed.
   - Title: replaced by the page title only when the stored title is empty or
     equals the URL.
   - Description (`extended`): filled from page metadata only when empty.
   - `dt`, `shared`, `toread` are resent unchanged.
5. If nothing changed, skip the write. Otherwise `posts/add` with `replace=yes`.
6. `--dry-run` prints each planned change and performs no `posts/add` calls.
   Line format: `<url>  +tag1 +tag2` plus `  title: "<old>" -> "<new>"` when
   the title changes.
7. Pages that return 404 or 410 are listed under `Dead links:` in the summary.
   Non-HTML URLs (PDF, images) and fetch errors are skipped with a reason.
8. Summary line: `Checked N, updated U, unchanged C, skipped S, dead D, failed F`
   (`updated` reads `would update` in dry-run).
9. Ctrl-C stops after the current bookmark and prints the summary. Writes
   already made stay made.

### Tag suggestion

Both suggesters return at most 5 tags, best first.

Keyword suggester (default, and fallback for `--ai`):

- Text = page title, description, meta keywords / `article:tag`, URL host
  labels and path segments.
- Tokenize on non-alphanumeric characters except `+`, `#`, `.` inside a word
  (so `c++`, `c#`, `node.js` survive). Lowercase. Drop tokens shorter than 2
  chars, all-digit tokens and a small English stop-word list.
- Only tags already in the user's vocabulary are suggested. A token matches a
  tag when their keys are equal; key = lowercase with `-` and `_` removed.
  Multi-word tags (`machine-learning`) also match the adjacent token pair.
- Score = number of matches in the text; ties broken by the tag's use count
  (higher first), then alphabetically. The returned tag uses the user's
  spelling from the vocabulary.

AI suggester (`--ai` with `ANTHROPIC_API_KEY` set):

- One Messages API call per bookmark, model from config, `max_tokens: 512`,
  structured output schema `{ tags: string[] }`.
- Sends: bookmark URL, title, page description, and the user's 300 most-used
  tag names. Nothing else (no notes, no `extended` text beyond the page
  description, no other bookmarks).
- Prompt asks for up to 5 tags, strongly preferring the given vocabulary, new
  tags only when nothing fits, lowercase, hyphen for spaces.
- Output is cleaned with the shared tag rules: suggestions matching a
  vocabulary tag by key take the vocabulary spelling; others are normalized;
  invalid ones dropped; duplicates removed; at most 5.
- `stop_reason` other than `end_turn`, unparsable JSON, or any
  `Anthropic::Errors::APIError` → that bookmark falls back to the keyword
  suggester. The first fallback prints one warning
  (`AI tagging failed (<error class>); using keyword matching.`). After
  3 consecutive API failures the run stops calling the API and uses keyword
  matching for the rest.
- Without `ANTHROPIC_API_KEY`, `--ai` prints
  `ANTHROPIC_API_KEY is not set; using keyword matching.` once and continues.
- Client options: `max_retries: 2`, `timeout: 30`.

### Shared tag rules

- `normalize(tag)`: strip; replace internal whitespace runs and commas with
  `-`; collapse repeated `-`; trim leading/trailing `-`; truncate to 255
  chars; empty → nil.
- Suggested new tags are also lowercased. A leading `.` is removed from
  suggestions so the tool never creates private tags by accident.
- The literal tags `unread` and `toread` are never suggested (Pinboard has a
  real unread flag).

### Metadata

- Only `http` and `https` URLs are fetched. Others are skipped as `unsupported scheme`.
- `Net::HTTP` GET, open timeout 5 s, read timeout 10 s, at most 5 redirects
  (relative `Location` resolved against the current URL), header
  `User-Agent: pinboard_tools/1.0 (+https://github.com/prokizzle/pinboard_tools)`,
  `Accept: text/html,application/xhtml+xml`.
- Body read in chunks and cut at 1 MiB (1_048_576 bytes); a cut body is still parsed.
- Only `text/html` and `application/xhtml+xml` bodies are parsed. Others
  return status `:not_html` with the content type.
- 404 and 410 → `:dead`. Other non-2xx → `:error` with the code. Network
  errors, timeouts, TLS errors, too many redirects → `:error` with a short reason.
- Parsing with Nokogiri (`Nokogiri::HTML5`):
  - title: `og:title`, then `twitter:title`, then `<title>`.
  - description: `og:description`, then `meta[name=description]`, then `twitter:description`.
  - keywords: `meta[name=keywords]` split on commas, plus every `article:tag`.
  - Whitespace collapsed, HTML entities decoded, title cut to 255 chars,
    description to 65536.
  - Character set: from the `Content-Type` header when present, else let
    Nokogiri detect it.

### `safari`

- macOS only; on other platforms exit 1 with `The safari command needs macOS.`
- Reads `~/Library/Safari/Bookmarks.plist` with CFPropertyList. Reading List =
  children of the top-level node whose `Title` is `com.apple.ReadingList`.
  Each leaf: `URLString`, `URIDictionary.title`, `ReadingList.PreviewText`,
  `ReadingList.DateAdded`.
- Permission errors (`Errno::EPERM`, `Errno::EACCES`) exit 1 with a message
  that Terminal needs Full Disk Access (System Settings > Privacy & Security >
  Full Disk Access).
- Each `http`/`https` item is added with `posts/add`: `url`, `description` =
  Reading List title (or page title from metadata when blank, or the URL),
  `extended` = preview text, `dt` = date added (UTC ISO 8601), `toread=yes`,
  `shared=no`, `replace=no`. Pinboard's `item already exists` counts as done
  (the bookmark is safe), and the existing bookmark is not modified.
- No tags are added by `safari`. Users run `tag` afterwards.
- `--clear`:
  - Refuses to run while Safari is running (`pgrep -x Safari`), exit 1 with
    `Quit Safari before using --clear.`
  - Before any change, copies the plist to
    `<config dir>/backups/Bookmarks-<YYYYMMDD-HHMMSS>.plist` (mode `0600`) and
    prints the path.
  - Removes only the items that were added or already existed. Failed items stay.
  - Writes the plist back in binary format via temp file + rename.
  - Prints a note that iCloud sync can bring items back if another device
    still has them.
- Without `--clear` the plist is never written.

### Output

- `--verbose` prints one line per bookmark (`ok`, `skip <reason>`, `dead`,
  `fail <reason>`). Without it, only warnings, the dry-run plan and the summary.
- Warnings go to stderr; plan and summary to stdout.

## Architecture

```
bin/pinboard_tools                        # requires lib, calls CLI.start
lib/pinboard_tools.rb                     # requires, no globbing
lib/pinboard_tools/version.rb             # VERSION = "1.0.0"
lib/pinboard_tools/errors.rb              # Error hierarchy
lib/pinboard_tools/config.rb              # load/write config, token checks
lib/pinboard_tools/tag_rules.rb           # shared tag normalization and merge
lib/pinboard_tools/pinboard/post.rb       # Post value object (Data.define)
lib/pinboard_tools/pinboard/client.rb     # HTTP, throttle, 429 backoff
lib/pinboard_tools/metadata/page.rb       # Page value object
lib/pinboard_tools/metadata/parser.rb     # HTML -> Page
lib/pinboard_tools/metadata/fetcher.rb    # URL -> FetchResult
lib/pinboard_tools/suggest/keyword.rb     # keyword suggester
lib/pinboard_tools/suggest/claude.rb      # AI suggester
lib/pinboard_tools/commands/tag.rb        # tag command
lib/pinboard_tools/safari/reading_list.rb # plist read, backup, remove
lib/pinboard_tools/commands/safari.rb     # safari command
lib/pinboard_tools/commands/init.rb       # init command
lib/pinboard_tools/cli.rb                 # Thor wiring, exit codes
```

Commands take their collaborators as keyword arguments (client, fetcher,
suggester, output streams, clock, sleeper) so tests inject fakes. Value objects
are immutable (`Data.define`); changes produce new objects with `#with`.

## Testing

- Minitest 6, `test/**/*_test.rb`, `rake test`. WebMock with
  `WebMock.disable_net_connect!` in the helper: no test reaches the network.
- Fixtures under `test/fixtures/` are handwritten: Pinboard JSON responses,
  HTML pages, an Anthropic Messages response. The Safari plist is built in a
  temp dir by the test with CFPropertyList. No real token, URL list or API key
  appears anywhere; placeholders look like `testuser:0123456789ABCDEF` and
  `sk-ant-test-placeholder`.
- Throttling and backoff tests inject a fake clock and a recording sleeper;
  no test sleeps.
- `rake` default runs tests and RuboCop. CI on GitHub Actions: Ruby 3.3 and
  3.4, `actions/checkout@v7`, `ruby/setup-ruby@v1` with `bundler-cache: true`,
  then `bundle exec rake`.

## Cleanup

- Delete `lib/Bookmarks.plist`, `config/pinboard.yml`, `lib/pinboard_tools/pinboard_tagger.rb`,
  `lib/pinboard_tools/srl_to_pinboard.rb`, `test/helper.rb`,
  `test/test_pinboard_tagger.rb`, `.document`.
- `.gitignore`: remove the `.yml` and `*.yml` lines (they would hide
  `.rubocop.yml` and the CI workflow); keep `Gemfile.lock`, `*.gem`, `.env`,
  `coverage`, `pkg` ignored.
- `.ruby-version` → `3.3`.
- The removed `lib/Bookmarks.plist` still exists in git history with old
  bookmark URLs. History is kept by decision; the README does not reference it.

## Docs

- README: what it does now (and what it no longer does), install, setup with
  token, examples for each command, the dry-run workflow, AI tagging privacy
  note: with `--ai`, each bookmark's URL, title and page description, plus
  the names of your 300 most-used tags, are sent to Anthropic; without
  `--ai` nothing leaves your machine except calls to Pinboard and to the
  bookmarked sites themselves. Safari notes (Full Disk Access, quit Safari,
  backups, iCloud). Development section (`bundle exec rake`).
- CHANGELOG.md (Keep a Changelog style): 1.0.0 dated on release with
  Added/Changed/Removed sections; 0.4 noted as the previous release.

## Risks

- Pinboard JSON shapes are not formally documented. Mitigation: defensive
  parsing plus one manual check by the maintainer against a real account
  before release (outside the test suite).
- Safari's plist layout may change between macOS versions. Mitigation: the
  reader fails with a clear message when `com.apple.ReadingList` is missing
  and never writes in that case.
- The `anthropic` gem pulls `opentelemetry-api` and `connection_pool`. It is
  required lazily, only when `--ai` is used with a key, so other commands
  start fast.
