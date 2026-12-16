#!/bin/sh
# Sources/MarkdownKit is the parser of objecthub/swift-markdownkit, vendored
# without its renderers: upstream ships a SwiftUI view (which the Command
# Line Tools cannot compile), highlight.js, Mermaid, KaTeX and WebKit glue,
# none of which lesewerk uses or wants in its binary. vendor/markdownkit holds
# the pinned upstream (UPSTREAM), the files taken (files.txt) and our changes
# to them (markdownkit.patch).
#
#   scripts/vendor-markdownkit.sh --check   fail unless Sources/MarkdownKit is
#                                           exactly upstream + patch (CI)
#   scripts/vendor-markdownkit.sh --latest  print the newest upstream tag
#   scripts/vendor-markdownkit.sh TAG       replace Sources/MarkdownKit with TAG
#                                           + patch, then update UPSTREAM
set -eu
cd "$(dirname "$0")/.."
dir=vendor/markdownkit
repo=$(sed -n 's/^repository=//p' $dir/UPSTREAM)
tag=$(sed -n 's/^tag=//p' $dir/UPSTREAM)
commit=$(sed -n 's/^commit=//p' $dir/UPSTREAM)

latest() {
	git ls-remote --tags --refs "$repo" | sed 's#.*refs/tags/##' |
		grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1
}

case ${1-} in
--latest) latest; exit ;;
--check) mode=check ;;
'' | -*) sed -n '2,/^set -eu/p' "$0" | sed '$d'; exit 2 ;;
*) mode=update tag=$1 commit= ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/lesewerk-vendor.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" "$repo" "$tmp/upstream"
have=$(git -C "$tmp/upstream" rev-parse HEAD)
if [ -n "$commit" ] && [ "$have" != "$commit" ]; then
	echo "error: upstream tag $tag is $have, expected $commit (tag moved?)" >&2
	exit 1
fi

mkdir "$tmp/tree"
while read -r f; do
	mkdir -p "$tmp/tree/$(dirname "$f")"
	cp "$tmp/upstream/Sources/MarkdownKit/$f" "$tmp/tree/$f"
done < $dir/files.txt
(cd "$tmp/tree" && patch -s -p1 --no-backup-if-mismatch) < $dir/markdownkit.patch

if [ $mode = check ]; then
	if ! diff -r "$tmp/tree" Sources/MarkdownKit; then
		echo "error: Sources/MarkdownKit differs from $tag + $dir/markdownkit.patch" >&2
		exit 1
	fi
	cmp -s "$tmp/upstream/LICENSE" $dir/LICENSE || { echo "error: $dir/LICENSE differs from upstream" >&2; exit 1; }
	echo "Sources/MarkdownKit = swift-markdownkit $tag ($commit) + patch"
	exit 0
fi

rm -rf Sources/MarkdownKit
cp -R "$tmp/tree" Sources/MarkdownKit
cp "$tmp/upstream/LICENSE" $dir/LICENSE
printf '# Upstream of Sources/MarkdownKit (scripts/vendor-markdownkit.sh).\nrepository=%s\ntag=%s\ncommit=%s\n' \
	"$repo" "$tag" "$have" > $dir/UPSTREAM
echo "Sources/MarkdownKit updated to $tag ($have). Check new upstream files the parser needs, build, test."
