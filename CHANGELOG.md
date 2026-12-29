# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.0.0] - 2026-12-28

### Added

- `init` command that verifies and saves a Pinboard API token (file mode 0600).
- `PINBOARD_TOKEN` environment variable and XDG config path.
- `tag --dry-run` to preview changes.
- `tag --ai` to suggest tags with Claude, preferring existing tags, with keyword fallback.
- Dead link report in the `tag` summary.
- `safari --clear` with a backup, a Safari-running check and selective removal.
- Throttling and 429 backoff for the Pinboard API.
- Test suite with fixtures, RuboCop and GitHub Actions CI (Ruby 3.3 and 3.4).

### Changed

- Page metadata comes from the page itself (OpenGraph, `<title>`, meta description).
- `tag` keeps existing tags, titles and descriptions and only fills blanks.
- Re-saving a bookmark keeps its date, privacy and unread flags.
- Safari's bookmarks are read with a real plist parser.
- Command line built with Thor. Requires Ruby 3.3 or newer.

### Security

- Page fetches refuse hosts that resolve to loopback, private, link-local, unique-local,
  carrier-grade NAT, multicast or unspecified addresses, on the first request and on every
  redirect. Each connection is pinned to the checked address, so DNS rebinding cannot get
  around the check. Refused bookmarks are reported as skipped.

### Fixed

- A page past the HTML5 parser's depth or attribute limits no longer stops `tag` or `safari`;
  it yields no metadata.
- The keyword suggester never suggests the reserved tags `unread` and `toread`.

### Removed

- Embedly support and the Embedly API key.
- Password login (`pinboard_user`, `pinboard_pass`).
- Automatic deletion of bookmarks whose page returns 404.
- The bundled `Bookmarks.plist` that replaced the user's Safari bookmarks file.

## [0.4]

Previous release: Embedly-based tagger, Safari Reading List importer and dead link remover.
