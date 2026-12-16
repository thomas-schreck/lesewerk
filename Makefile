# lesewerk — Build ohne Xcode (nur Command Line Tools)
APP := dist/lesewerk.app
# Release version and build number; the release workflow passes them from the tag.
# Local builds take the version from the nearest git tag, e.g. 0.2.0+5.gabc1234
# five commits after v0.2.0 (scripts/version.sh); computed once per run.
VERSION ?= $(eval VERSION := $(shell scripts/version.sh))$(VERSION)
BUILD   ?= 1
COMMIT  ?= $(shell git rev-parse --short HEAD 2>/dev/null)

.PHONY: test build app install-app dist sbom vendor-check clean coverage format lint icon

test:
	swift test

build:
	swift build -c release --product LesewerkApp
	swift build -c release --product LesewerkImageDecoder

# Tests with line coverage per module (Markdown table).
coverage:
	swift test --enable-code-coverage
	@scripts/coverage.sh

# swift-format from the toolchain (Swift 6+); config in .swift-format. The
# vendored parser keeps its upstream formatting.
SWIFT_FORMAT ?= swift format
FORMAT_PATHS := Package.swift Sources/LesewerkCore Sources/LesewerkApp Tests
format:
	$(SWIFT_FORMAT) format --in-place --recursive --parallel $(FORMAT_PATHS)

lint:
	$(SWIFT_FORMAT) lint --strict --recursive --parallel $(FORMAT_PATHS)

# Sources/MarkdownKit must be exactly upstream plus our patch.
vendor-check:
	scripts/vendor-markdownkit.sh --check

# App-Bundle von Hand zusammensetzen und ad-hoc signieren (wie hexwerk):
# Hardened Runtime ohne Ausnahmen, App Sandbox (Resources/lesewerk.entitlements).
XPC = $(APP)/Contents/XPCServices/de.schreck-thomas.lesewerk.ImageDecoder.xpc
# Sparkle (updates) from the resolved package.
SPARKLE := .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	# Leere .lproj-Ordner: daran wählt AppKit die Sprache seiner eigenen Texte.
	mkdir -p $(APP)/Contents/Resources/en.lproj $(APP)/Contents/Resources/de.lproj
	printf '"Markdown Document" = "Markdown-Dokument";\n"Plain Text" = "Reiner Text";\n' > $(APP)/Contents/Resources/de.lproj/InfoPlist.strings
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" \
		-c "Set :CFBundleVersion $(BUILD)" -c "Add :LesewerkCommit string $(COMMIT)" $(APP)/Contents/Info.plist
	cp .build/release/LesewerkApp $(APP)/Contents/MacOS/LesewerkApp
	# Resource bundles of packages (SwiftMath's fonts). Their accessor looks in
	# Contents/Resources and stops the app if the bundle is missing.
	cp -R .build/release/*.bundle $(APP)/Contents/Resources/
	# SwiftMath loads its fonts one at a time, by name, and lesewerk uses only
	# the default, Latin Modern Math: the other 12 fonts (about 6 MB) go.
	# Where mathFonts.bundle sits inside differs between toolchains, so search;
	# exactly one must be found.
	fonts=$$(find $(APP)/Contents/Resources -type d -name mathFonts.bundle) && test -d "$$fonts" && \
	find "$$fonts" -type f ! -name 'latinmodern-math.*' ! -name 'GUST-FONT-LICENSE.txt' ! -name LICENSE -delete
	cp THIRD_PARTY_NOTICES.md LICENSE $(APP)/Contents/Resources/
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	# Image decoder service: its own sandbox without file or network access,
	# signed before the app that contains it.
	mkdir -p $(XPC)/Contents/MacOS
	cp Resources/ImageDecoder-Info.plist $(XPC)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" -c "Set :CFBundleVersion $(BUILD)" $(XPC)/Contents/Info.plist
	cp .build/release/LesewerkImageDecoder $(XPC)/Contents/MacOS/LesewerkImageDecoder
	codesign --force --sign - --options runtime --entitlements Resources/imagedecoder.entitlements $(XPC)
	# Sparkle, re-signed inside out: its installer, the downloader with the
	# only network entitlement in the bundle, its helpers, then the framework.
	mkdir -p $(APP)/Contents/Frameworks
	ditto $(SPARKLE) $(APP)/Contents/Frameworks/Sparkle.framework
	codesign --force --sign - --options runtime $(APP)/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc
	codesign --force --sign - --options runtime --entitlements Resources/sparkle-downloader.entitlements \
		$(APP)/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc
	codesign --force --sign - --options runtime $(APP)/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate
	codesign --force --sign - --options runtime $(APP)/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app
	codesign --force --sign - --options runtime $(APP)/Contents/Frameworks/Sparkle.framework
	codesign --force --sign - --options runtime --entitlements Resources/lesewerk.entitlements $(APP)
	@echo "→ $(APP)"

# Ersetzt /Applications/lesewerk.app (alte Version in den Papierkorb).
install-app: app
	@if [ -d /Applications/lesewerk.app ]; then \
		osascript -e 'tell application "Finder" to delete POSIX file "/Applications/lesewerk.app"' >/dev/null; fi
	cp -R $(APP) /Applications/lesewerk.app
	# Refresh "Open With" now instead of at next login.
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/lesewerk.app
	@echo "→ /Applications/lesewerk.app"

# Release artifacts: app as DMG and ZIP, SHA256SUMS.
dist: app
	rm -rf .build/dist && mkdir -p .build/dist/dmg
	rm -f dist/lesewerk-*.dmg dist/lesewerk-*.zip dist/SHA256SUMS
	ditto -c -k --keepParent $(APP) dist/lesewerk-$(VERSION).zip
	cp -R $(APP) .build/dist/dmg/ && ln -s /Applications .build/dist/dmg/Applications
	hdiutil create -quiet -volname "lesewerk $(VERSION)" -srcfolder .build/dist/dmg -ov -format UDZO dist/lesewerk-$(VERSION).dmg
	cd dist && shasum -a 256 lesewerk-$(VERSION).dmg lesewerk-$(VERSION).zip > SHA256SUMS
	@cat dist/SHA256SUMS

# SPDX SBOM of a release (dist/lesewerk-$(VERSION).spdx.json).
sbom:
	mkdir -p dist
	scripts/sbom.py "$(VERSION)" -o dist/lesewerk-$(VERSION).spdx.json

clean:
	swift package clean
	rm -rf dist

# App icon from Resources/icon/logo.swift (only needed after changing it).
icon:
	rm -rf .build/icon && mkdir -p .build/icon/AppIcon.iconset
	swiftc -O Resources/icon/logo.swift -o .build/icon/logo
	for s in 16 32 128 256 512; do \
		.build/icon/logo $$s .build/icon/AppIcon.iconset/icon_$${s}x$${s}.png; \
		.build/icon/logo $$((s*2)) .build/icon/AppIcon.iconset/icon_$${s}x$${s}@2x.png; \
	done
	iconutil -c icns .build/icon/AppIcon.iconset -o Resources/AppIcon.icns
	.build/icon/logo 192 Resources/icon/README-icon.png
