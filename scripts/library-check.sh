#!/bin/sh
# Compares the versions of the libraries Xee bundles with their latest releases, as part of
# the monthly check in FORK-CHECK.md:
#
#   scripts/library-check.sh
#
# One line per library: name, the version in this repository, the latest release, and
# "UPDATE" when they differ, followed by where to read the release notes. Pre-releases
# (alpha, beta, rc; libjpeg-turbo's x.y.9x betas are not marked as releases on GitHub)
# are left out. XADMaster (our fork) and UniversalDetector (cooViewer's) are pinned to commits;
# the pinned commit is compared with the head of the branch, and so is the commit of
# cooViewer's XADMaster that our fork is based on.
#
# Needs git and gh (logged in). Reads nothing but public tags and releases.
set -eu
cd "$(dirname "$0")/.."

# The highest stable version among the tags of a git repository. $2 is a sed expression
# that turns a tag name into a plain version (1.2.3) and drops every other tag.
latest_tag() {
	git ls-remote --tags --refs "$1" | sed -n "s|.*refs/tags/||; $2" | sort -V | tail -1
}

report() {   # name, ours, latest, release notes
	status=""
	[ "$2" != "$3" ] && status="UPDATE"
	printf '%-28s %-10s %-10s %-6s %s\n' "$1" "$2" "$3" "$status" "$4"
}

printf '%-28s %-10s %-10s %-6s %s\n' library ours latest "" "release notes"

# libjpeg-turbo: the version is in its build script.
ours=$(sed -n 's/^VERSION=//p' scripts/build-libjpeg-turbo.sh)
latest=$(gh api repos/libjpeg-turbo/libjpeg-turbo/releases/latest --jq .tag_name)
report libjpeg-turbo "$ours" "$latest" https://github.com/libjpeg-turbo/libjpeg-turbo/releases

# libpng: the sources are in Vendor/libpng; tags look like v1.6.59.
ours=$(sed -n 's/^#define PNG_LIBPNG_VER_STRING "\(.*\)"/\1/p' Vendor/libpng/png.h)
latest=$(latest_tag https://github.com/pnggroup/libpng.git 's/^v\([0-9]*\.[0-9]*\.[0-9]*\)$/\1/p')
report libpng "$ours" "$latest" https://github.com/pnggroup/libpng/blob/libpng16/ANNOUNCE

# giflib: the sources are in Vendor/giflib; it lives on SourceForge, tags look like 6.1.3.
ours=$(awk '/#define GIFLIB_(MAJOR|MINOR|RELEASE)/ { version = version (version ? "." : "") $3 } END { print version }' Vendor/giflib/gif_lib.h)
latest=$(latest_tag https://git.code.sf.net/p/giflib/code 's/^\([0-9]*\.[0-9]*\.[0-9]*\)$/\1/p')
report giflib "$ours" "$latest" https://sourceforge.net/p/giflib/code/ci/master/tree/NEWS

# Zstandard: its decoder is in our fork of XADMaster; the version is read from the pinned commit.
pinned=$(sed -n 's/^XADMASTER_COMMIT=\([0-9a-f]*\).*/\1/p' scripts/build-xadmaster.sh)
ours=$(gh api "repos/Metal-Snake/XADMaster/contents/zstd/zstd.h?ref=$pinned" -H 'Accept: application/vnd.github.raw' |
	awk '/#define ZSTD_VERSION_(MAJOR|MINOR|RELEASE)/ { version = version (version ? "." : "") $3 } END { print version }')
latest=$(latest_tag https://github.com/facebook/zstd.git 's/^v\([0-9]*\.[0-9]*\.[0-9]*\)$/\1/p')
report zstd "$ours" "$latest" https://github.com/facebook/zstd/releases

# XADMaster, what our fork of it is based on, and UniversalDetector: pinned commits.
for library in XADMASTER XADMASTER_BASE UNIVERSALDETECTOR; do
	repository=$(sed -n "s|^${library}_REPOSITORY=https://github.com/\(.*\)\.git|\1|p" scripts/build-xadmaster.sh)
	ours=$(sed -n "s/^${library}_COMMIT=\([0-9a-f]*\).*/\1/p" scripts/build-xadmaster.sh)
	branch=$(sed -n "s/^${library}_COMMIT=.*# \([^,]*\),.*/\1/p" scripts/build-xadmaster.sh)
	latest=$(gh api "repos/$repository/branches/$branch" --jq .commit.sha)
	report "$repository" "$(echo "$ours" | cut -c1-7)" "$(echo "$latest" | cut -c1-7)" \
		"https://github.com/$repository/compare/$ours...$branch"
done
