<p align="center"><img src="Resources/icon/README-icon.png" width="96" alt=""></p>

# lesewerk

[![CI](https://github.com/thomas-schreck/lesewerk/actions/workflows/ci.yml/badge.svg)](https://github.com/thomas-schreck/lesewerk/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/thomas-schreck/lesewerk/badge)](https://scorecard.dev/viewer/?uri=github.com/thomas-schreck/lesewerk)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/18231/badge)](https://www.bestpractices.dev/projects/18231)

A plain Markdown viewer for macOS: one window per file, light and dark mode
from the system, Vim keys for reading. Nothing else: no editor, no history,
no themes.

> **Status:** early, single-maintainer project.

## Features

- Renders CommonMark plus GitHub's tables, task lists, strikethrough, footnotes,
  alerts (`> [!NOTE]`) and bare URLs; YAML front matter is hidden
- Reloads when the file is saved, keeping the scroll position
- Typesets math: `$…$` in the line, `$$…$$` and ` ```math ` blocks
- Draws Mermaid diagrams (flowchart, sequence, state, class, ER, XY chart);
  natively, without a web view
- Follows the system appearance (light/dark), no settings
- Vim keys (below); text can be selected and copied
- Search with highlighting, `n`/`N` to step through the matches
- Links: web and mail links open in the default apps, links to other
  Markdown files open in lesewerk, `#anchors` jump to headings
- Opens `.md` files from Finder (it registers as their default viewer)
- Shows other text files (`.txt`, logs) as written: monospaced, with every line
  break and no markup; choose it with *Open With* in the Finder
- Quick Look: space in the Finder shows the file as lesewerk does, without
  images. If another Markdown previewer is installed, choose lesewerk in
  System Settings > General > Login Items & Extensions > Quick Look.

## Keys

| Key | Action |
|---|---|
| `j` / `k`, `Ctrl-e` / `Ctrl-y` | scroll down / up |
| `Ctrl-d` / `Ctrl-u` | half a page down / up |
| `Ctrl-f` / `Ctrl-b`, `Space` | a page down / up |
| `gg` / `G` | top / bottom |
| `]]` / `[[` | next / previous heading |
| `t` | list of headings: `j`/`k` choose, Return jumps, `Esc` closes |
| `h` / `l` | wide code blocks and tables left / right |
| `/` or `?` then Return | search down or up; `Esc` in the field cancels |
| `n` / `N` | next / previous match (reversed after `?`) |
| `Esc` | clear the search |
| `q` | close the window |
| `⌘+` / `⌘-` / `⌘0` | text bigger / smaller / actual size (all windows, remembered) |

A count works as in Vim: `5j`, `3 Ctrl-d`.

## Security

lesewerk treats every file as hostile. The parser is pure Swift (no C
Markdown library, no WebKit, no JavaScript), deep nesting and huge files are
bounded, images from the web load only on request through a separate
process, local ones only from folders you allow, after format and size checks; links can only open web/mail URLs and
Markdown files, and the app runs in the App Sandbox with read-only access to
the files and folders you open and no network of its own. Details, known gaps and how it is tested:
[SECURITY.md](SECURITY.md).

## Updates

lesewerk updates itself with [Sparkle](https://sparkle-project.org). On the
second start it asks whether to check automatically; then it reads the appcast
of the latest release
(`github.com/thomas-schreck/lesewerk/releases/latest/download/appcast.xml`)
once a day and asks before installing a newer version. *lesewerk > Check for
Updates…* checks at once. Updates and the appcast are signed (EdDSA) and
verified before anything is installed; pre-releases are not offered. The
download runs in Sparkle's own sandboxed service. Only release builds check;
builds made with `make app` never do.

## Install

Requires macOS 26 or later on Apple silicon.

With [Homebrew](https://brew.sh):

```sh
brew tap thomas-schreck/tap
brew trust thomas-schreck/tap      # Homebrew asks before using third-party taps
brew install --cask thomas-schreck/tap/lesewerk
```

Or download the DMG from the [releases](https://github.com/thomas-schreck/lesewerk/releases)
(signed with a Developer ID and notarized by Apple), or build it:

```sh
make install-app     # needs the Command Line Tools, no Xcode
```

## Limitations

- Local PNG, JPEG and GIF images are shown once you allow their folder
  (lesewerk asks); images from the web load only after "Load Images", per
  window (see SECURITY.md).
- Images inside a line of text show their alt text; images in a paragraph
  of their own are drawn.
- No syntax highlighting in code blocks.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [GOVERNANCE.md](GOVERNANCE.md).
Security issues: [SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE). The vendored parser is Apache-2.0, see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
