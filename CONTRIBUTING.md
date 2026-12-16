# Contributing to lesewerk

Thanks for helping! Please read [GOVERNANCE.md](GOVERNANCE.md) first — in
short: **every change starts with an issue and arrives as a pull request.**

## Build and test

Requirements: macOS 26 or later with the Swift 6.2 toolchain (Command Line
Tools or Xcode). No other dependencies.

```sh
swift build          # debug build of the core and the app
swift test           # run the test suite
make app             # assemble dist/lesewerk.app (signed ad hoc, sandboxed)
make install-app     # replace /Applications/lesewerk.app
make vendor-check    # Sources/MarkdownKit is exactly upstream + patch
```

Changes to parsing should survive a longer fuzz run, e.g.
`LESEWERK_FUZZ_SCALE=100 swift test --filter FuzzTests`
(see "How lesewerk is tested" in [SECURITY.md](SECURITY.md)).

`make app` takes the version from the nearest release tag
(`scripts/version.sh`): `0.2.0` on the tag itself, `0.2.0+5.gabc1234` five
commits later, `+dirty` with uncommitted changes. Without git or tags it
falls back to `Resources/Info.plist`; `make app VERSION=…` overrides it.
`scripts/version-test.sh` tests the script.

## The vendored parser

`Sources/MarkdownKit` is not edited by hand. To change it, edit the files,
regenerate `vendor/markdownkit/markdownkit.patch` from a diff against the
pinned upstream, and check with `make vendor-check`. To move to a new
upstream release (the weekly *Upstream* workflow fails when there is one):

```sh
scripts/vendor-markdownkit.sh 2.4.0   # clone, copy files.txt, apply the patch
swift build && swift test
```

Read the upstream changes before updating, add new parser files the build
needs to `vendor/markdownkit/files.txt`, and update `THIRD_PARTY_NOTICES.md`.

## Coverage and formatting

```sh
make coverage        # swift test --enable-code-coverage + line coverage per module
make lint            # swift-format check (config in .swift-format)
make format          # swift-format in place
```

- **Coverage** runs in CI on every pull request (workflow *Coverage*); the
  table is in the job summary. It is informational, there is no threshold.
  The app target has no tests and is not measured; keep logic in
  `LesewerkCore`.
- **swift-format** uses the `swift format` command of the Swift 6 toolchain.
  The vendored parser keeps its upstream formatting and is not checked.

## Workflow

1. Find or open an issue and say that you are working on it.
2. Fork the repository and create a branch from `main`, named after the issue,
   e.g. `fix/12-search-skips-tables`.
3. Make focused commits. Commit messages: short imperative summary line
   (≤ 72 characters), blank line, explanation of *why*. Reference the issue.
4. Add or update tests. Bug fixes need a regression test that fails without
   the fix.
5. Run `swift test` locally.
6. Open a pull request using the template. Start the description with
   `Closes #<issue>`.

## Code guidelines

- Swift 6 with strict concurrency; keep the code warning-free.
- Treat every input file as hostile: no traps on malformed data, no
  unbounded recursion, memory or time.
- No network access, no image loading, no new URL schemes without an issue
  that discusses the risk (see SECURITY.md).
- No `@State` in the app: it is a macro in current SDKs and its plugin is
  missing from the Command Line Tools. Use an `ObservableObject`.
- Code comments explain *why*, not *what*.
- User-facing texts are English source literals wrapped in `L("…")`, with the
  German translation in `Sources/LesewerkCore/Localization.swift`. Use format
  specifiers instead of interpolation (`L("%ld of %ld", a, b)`).
  `LocalizationTests` fails for missing or unused translations.

## Licensing

By submitting a contribution you agree that it is licensed under the
project's MIT License. Do not add code or data under incompatible licenses.
New dependencies must be discussed in an issue first and added to
`THIRD_PARTY_NOTICES.md`.
