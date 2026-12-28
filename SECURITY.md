# Security policy

lesewerk is built to open Markdown files from anywhere, so every file is
treated as hostile. Bugs that let a crafted file crash or hang the app,
exhaust memory, load anything from the network unasked, read files the user did not
open, or make a click on a link start a program or open a non-Markdown file
are security issues.

## Reporting a vulnerability

Please **do not open a public issue.** Report privately via GitHub:
**Security → Report a vulnerability** in this repository
(private vulnerability reporting).

Include the affected version or commit, a minimal Markdown file that
reproduces the problem, and the observed behavior. You will get an answer
within 14 days. Fixes are developed in a private advisory and published
together with the advisory once a release is available. Reporters are
credited unless they prefer otherwise.

## Supported versions

Only the latest release and `main` receive security fixes.

## Design

- **Memory-safe parsing.** The whole path from file to screen is Swift:
  the parser is the pure Swift parser of
  [swift-markdownkit](https://github.com/objecthub/swift-markdownkit), the
  views are SwiftUI, formulas are typeset by the pure Swift
  [SwiftMath](https://github.com/mgriebling/SwiftMath), diagrams are drawn
  by the pure Swift
  [beautiful-mermaid-swift](https://github.com/lukilabs/beautiful-mermaid-swift)
  with [elk-swift](https://github.com/lukilabs/elk-swift) for the layout. There is no C
  Markdown library (cmark, md4c), no WebKit and no JavaScript in the app.
- **Only the parser is vendored.** Upstream also ships a SwiftUI view,
  highlight.js, Mermaid, KaTeX and WebKit glue. `Sources/MarkdownKit` takes
  only the parser files (`vendor/markdownkit/files.txt`) at a pinned commit
  (`vendor/markdownkit/UPSTREAM`), with the changes in
  `vendor/markdownkit/markdownkit.patch` (which also fixes parse times that
  grew quadratically with the length of a paragraph). CI (`make vendor-check`) clones
  upstream and fails unless the folder is exactly that; a weekly job reports
  new upstream releases.
- **Depth and size limits.** The parser handles arbitrarily deep nesting
  (100,000 nested quotes parse in well under a second), but a tree that deep
  would overflow the stack of the recursive SwiftUI views. `MarkdownDocument`
  converts the parse tree into a model of its own in which blocks nest at
  most 24 levels and inline markup at most 24 levels; anything deeper becomes
  plain text, collected with an explicit stack. Files larger than 8 MiB are
  refused by their size, before they are read, when opened and when they
  change on disk. Parsing runs off the main thread; while a document is
  parsed after a change, further changes lead to one more parse, not one
  each.
- **Views per block.** Top-level blocks are drawn as they scroll into view,
  but each one as a whole. A block with more than 20,000 parts (blocks, list
  items, table cells, images) is shown as plain text in small blocks, below
  a note that says so.
- **Formulas.** TeX between `$` is parsed by the vendored upstream math
  parser and typeset by SwiftMath into images. Formulas longer than 1000
  characters, those SwiftMath rejects and results larger than 4000 points
  are shown as source, and so are those after the first 1000 of a top-level
  block (all footnotes count as one). At 1000 characters the slowest input
  found (330 nested roots) takes about 0.07 s; deep nesting of braces, fractions, roots,
  `\left`/`\right` and exponents does not crash it. SwiftMath is pinned
  in `Package.resolved`; Dependabot proposes updates as pull requests.
- **Diagrams.** `mermaid` code blocks of at most 300 lines and 20,000
  characters are drawn; larger ones, unsupported diagram types and
  diagrams over 8000 points are shown as source. The layout time grows
  steeply with the number of edges (a dense diagram at the limit takes
  about 1 s, one with 1600 edges more than 2 minutes), so diagrams are drawn
  off the main thread, one at a time; the window never waits for them.
  Sources that may have more than 600 edges (`a & b --> c & d` puts many in
  one line) and XY charts with extreme or nearly equal numbers, for which
  the library never finishes, are shown as source, too.
  Deep subgraph nesting, cycles, very long labels and garbage input were
  tried without a crash. Both packages are pinned in `Package.resolved`.
- **Bounded memory for rendered images.** A diagram has at most 32
  megapixels (drawn at 1x instead of 2x when larger, refused beyond); a
  formula at most 4000 × 1000 points. Drawn diagrams, typeset formulas and
  decoded images are cached by bytes (256 MB, 128 MB and 256 MB), the
  oldest dropped first. A view keeps its image when the cache drops it;
  for diagrams, views and cache together hold at most 1 GB, and further
  diagrams are shown as source with the reason.
- **Quick Look preview.** Pressing space in the Finder shows a Markdown
  file through an app extension in its own sandboxed process
  (`LesewerkQuickLook.appex`, `Resources/quicklook.entitlements`: the
  sandbox and nothing else), which Quick Look gives read access to the
  previewed file only. It uses the same parser, limits and views as the
  app, shows no images (neither local nor from the web) and opens no
  links.
- **Images from the web only on request.** They would tell their server
  that the document was opened (tracking pixels), so a document with such
  images shows a bar, and they load only after "Load Images", for that
  window. The app has no network access: the image fetcher service, with
  the sandbox and outgoing connections and nothing else, downloads them
  and hands the bytes back undecoded; the decoder service decodes them as
  local ones. It fetches https only, without cookies, cache or
  credentials, at most 20 MiB in 15 s, follows at most 5 redirects, and
  refuses hosts on this machine or the local network by name or address
  (`localhost`, `.local`, `.home.arpa`, private, loopback and link-local
  addresses, short forms like `127.1` included), also as redirect
  targets, so a document cannot make lesewerk send requests to a router.
- **Local images after the user allows the folder.** Local images need read
  access the sandbox does not give: the user allows a folder once in an open panel, and lesewerk keeps
  a read-only security-scoped bookmark for it. The document chooses the
  image paths, so it does not choose the folder: lesewerk never offers the
  home folder or one above it, a folder right below the root, or a hidden
  folder or ~/Library (unless the document is in it); images there stay
  unloaded, and the offer shows the full path. The same grants, and the
  same rules, let a link open another Markdown file: lesewerk asks for its
  folder when the link is clicked. "Remove Folder Access" in the app menu
  takes every grant back. Before ImageIO sees a file,
  lesewerk checks that it is a regular file of at most 20 MiB, that
  its first bytes are PNG, JPEG or GIF (not the file name; TIFF, HEIC, SVG,
  PDF, WebP and the other formats the system decodes are refused), that
  ImageIO detects the same type, and that the image has at most 50
  megapixels, read from the header before decoding. It decodes scaled down
  to 4096 pixels per side. Tests feed it a real
  decompression bomb (a 64-megapixel PNG of a few KB), headers that claim
  sizes which overflow, truncated and randomly corrupted files. Raw HTML is
  shown as source, never interpreted.
- **Images are decoded in a separate process.** ImageIO runs only in the
  XPC service `LesewerkImageDecoder` inside the app bundle, whose sandbox
  has no entitlement at all: it cannot read the user's files (not even the
  opened document or the allowed folders) and has no network. The app reads
  the file, runs the checks that need no decoder (regular file, size,
  signature) and sends the bytes; the service sends back RGBA pixels. The
  app does not trust that answer: width, height and byte count must match
  exactly and stay within the limits, or the image is not shown. A crash or
  no answer within 10 s fails only that image; the app keeps running and
  launchd starts the service again for the next one. The service exits
  after 20 s without work, so a later batch of images gets a fresh process.
  CI checks that the service is in the bundle, signed with the Hardened
  Runtime and has exactly the sandbox entitlement.
- **Link policy** (`LinkPolicy`): a click opens `http`, `https` and `mailto`
  links in the default apps, opens Markdown files (`.md`, `.markdown`, ...)
  in lesewerk and jumps to `#anchors`. Everything else is blocked with a beep:
  `file:` links to apps or scripts, `javascript:`, `data:` and any other URL
  scheme an installed app may handle. A link whose text is a web address of
  another host than its target (`[https://bank.example](https://evil.example)`)
  asks before it opens.
- **App Sandbox.** The app runs in the App Sandbox with these
  entitlements besides the sandbox itself: read-only access to files the user
  opens (`Resources/lesewerk.entitlements`), and read-only bookmarks for
  the folders the user allows for images, plus the two mach-lookup names of
  Sparkle's installer service. It has no network access, cannot
  write files and cannot read other files, even ones next to the document,
  unless the user allowed their folder.
- **Updates** (Sparkle): Sparkle's downloader service
  (`Sparkle.framework/XPCServices/Downloader.xpc`, sandboxed,
  `Resources/sparkle-downloader.entitlements`) fetches the appcast of the latest release and the update. Both are signed
  with an EdDSA key whose public half is in `Info.plist`. The app never
  accepts an unsigned appcast (`SURequireSignedFeed` with
  `SUSignedFeedFailureExpirationInterval` 0; the default accepts one after 20
  days of failures, and then an update on its code signature alone), the
  appcast must name this app (`SURequireFeedBundleIdentifier`; the EdDSA key
  is shared with hexwerk and Fernwerk), updates are installed only after
  asking, and the update is checked before it is unpacked
  (`SUVerifyUpdateBeforeExtraction`). CI checks that the app
  has no network entitlement and that the downloader and the image fetcher
  have exactly sandbox and network client.
- **Hardened Runtime and signing.** Releases are signed with a Developer
  ID and notarized; the release workflow checks that the app has no
  exception in the Hardened Runtime. Local and CI builds are signed ad hoc
  and turn off library validation, since ad-hoc code has no Team ID to
  match the embedded `Sparkle.framework`; they never check for updates
  (only `make dist UPDATES=1` in the release workflow turns updates on).
- **Release secrets.** The release job runs in the GitHub environment
  `release`, which only `v*` tags may use and which the maintainer approves
  for every run. The update signing key is passed only to the step that
  signs the appcast.

### Known gaps

- The image decoder service lives for a batch of images, not for one: a
  flaw exploited by one image could change the pixels of the images that
  follow within 20 s. A process per image would need the service to exit
  after each one, and launchd delays such restarts by about 10 s per image.
  Like every sandboxed process, the service can read system files that are
  readable by all (such as `/etc/hosts`), not user data.
- SwiftUI and AppKit draw the text; their text layout and the system fonts
  are Apple's code (C, C++ and Objective-C) and out of reach of this
  project.
- SwiftMath typesets on the main thread; a document with many formulas
  near the length limit can make scrolling slow. Its fonts are drawn by
  Core Text (Apple's code).
- Views keep local and web images (at most 64 MB each) and typeset formulas
  that the cache has dropped, without a common limit: a document with
  dozens of large photos in an allowed folder can take gigabytes.
- A public host name that resolves to a local address (DNS rebinding) is
  not caught by the image fetcher's host rules; the fetch still is a GET
  of an image, from a process without files, whose answer is only shown
  as an image.
- Sparkle's installer (`Installer.xpc`, `Autoupdate`, `Updater.app`) runs
  outside the sandbox, as Sparkle requires to replace the app. It installs
  only an update whose EdDSA signature matches the key in the app.
- The vendored parser is upstream code; lesewerk's tests check its output on
  hostile input but do not audit it line by line.

## How lesewerk is tested

- **Unit and regression tests** (`swift test`, every pull request): every
  hostile-input bug that gets fixed gets a test with its reproducer.
  `HostileInputTests` cover deep nesting of quotes, lists, emphasis and
  links, long unmatched delimiter runs and huge tables, each with a time
  limit.
- **Fuzz tests** (`Tests/LesewerkCoreTests/FuzzTests.swift`): seeded,
  mutation-based tests of the parse path, the search and the anchors. Every
  `swift test` runs a few hundred inputs; the nightly `Fuzz` workflow runs
  far more, also under Address Sanitizer. Locally:
  `LESEWERK_FUZZ_SCALE=100 swift test --filter FuzzTests` (the first line of
  the output has the seed that reproduces a run). Apple's toolchains ship no
  libFuzzer runtime, so these are plain Swift Testing tests.
- **Address Sanitizer** (`Sanitizers` workflow, pull requests and weekly).
- **CodeQL** code scanning for Swift (pull requests, `main` and weekly).

## Supply chain

- **Dependencies:** besides the vendored parser four Swift packages:
  SwiftMath, beautiful-mermaid-swift, elk-swift (through the latter) and
  Sparkle, pinned in `Package.resolved`. Dependabot proposes updates of the
  packages and the GitHub Actions; the `Upstream` workflow watches
  swift-markdownkit.
- **Pinned actions:** workflows reference actions by commit SHA and check out
  without persisted credentials.
- **Releases:** only the maintainer can create `v*` tags (repository
  ruleset). Release artifacts carry build provenance attestations:

  ```sh
  gh attestation verify lesewerk-<version>.dmg -R thomas-schreck/lesewerk
  ```
- **SBOM:** every release ships `lesewerk-<version>.spdx.json`, an SPDX 2.3
  SBOM generated by `scripts/sbom.py`, attested for the DMG and ZIP:

  ```sh
  gh attestation verify lesewerk-<version>.dmg -R thomas-schreck/lesewerk \
    --predicate-type https://spdx.dev/Document/v2.3
  ```
- **OpenSSF Scorecard:** `.github/workflows/scorecard.yml` scores the
  repository's supply-chain practices weekly and on every push to `main`;
  results are on [scorecard.dev](https://scorecard.dev/viewer/?uri=github.com/thomas-schreck/lesewerk)
  and in code scanning.
