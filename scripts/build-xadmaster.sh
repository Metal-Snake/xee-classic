#!/bin/sh
# Builds XADMaster.framework and UniversalDetector.framework, which Xee uses to read
# archives and as its file handle classes (CSHandle and friends), as universal (arm64 +
# x86_64) frameworks, and puts them into the repository root, where the Xcode project
# expects them.
#
#   scripts/build-xadmaster.sh
#   XADMASTER_SOURCE=../XADMaster scripts/build-xadmaster.sh   # commits not pushed yet
#
# Needs git and Xcode. XADMaster comes from our own fork (branch xee, described in its
# XEE.md): Xee's corrections on top of cooViewer's fork, which carries MacPaw's master plus
# about 50 memory-safety fixes. UniversalDetector comes from cooViewer's fork directly.
#
# To change XADMaster, commit to the branch xee of the fork, never here. Then change the
# commit below, run this script and the tests (XeeArchiveTests and the image loader tests)
# and commit both frameworks together with this script. After merging cooViewer's branch
# into the fork, change XADMASTER_BASE_COMMIT as well.
set -eu

XADMASTER_REPOSITORY=https://github.com/Metal-Snake/XADMaster.git
XADMASTER_COMMIT=8144749289ae906a19a0b0701870568f3d8f34b0 # xee, 2026-12-24
# What the fork is based on; only read by library-check.sh.
XADMASTER_BASE_REPOSITORY=https://github.com/shunnag/XADMaster.git
XADMASTER_BASE_COMMIT=2a3fedc0e0d23eb38817d37804cde46b32a9765f # cooviewer-modernization, 2026-08-31
UNIVERSALDETECTOR_REPOSITORY=https://github.com/shunnag/universal-detector.git
UNIVERSALDETECTOR_COMMIT=a857fc6b83c7e7449a80f760375d4289a0c8dada # cooviewer-modernization, 2026-08-17
DEPLOYMENT_TARGET=12.0

# Headers Xee includes that XADMaster does not make public. The headers they include in
# turn are added as well.
EXTRA_HEADERS="CSFileHandle.h CSMultiHandle.h CSZlibHandle.h CSByteStreamHandle.h
XADSWFGeometry.h XADSWFParser.h XADSWFTagParser.h PDF/PDFParser.h PDF/PDFStream.h"

repository=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# XADMaster's project refers to UniversalDetector as a sibling folder of that name.
fetch() {
	git clone -q "$1" "$work/$2"
	git -C "$work/$2" checkout -q "$3"
	test "$(git -C "$work/$2" rev-parse HEAD)" = "$3"
}
fetch "${XADMASTER_SOURCE:-$XADMASTER_REPOSITORY}" XADMaster "$XADMASTER_COMMIT"
fetch "$UNIVERSALDETECTOR_REPOSITORY" UniversalDetector "$UNIVERSALDETECTOR_COMMIT"

xcodebuild -project "$work/XADMaster/XADMaster.xcodeproj" -target XADMaster -configuration Release \
	ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
	CODE_SIGN_IDENTITY=- SYMROOT="$work/products" OBJROOT="$work/objects" >"$work/build.log" 2>&1 ||
	{ tail -30 "$work/build.log"; exit 1; }
products="$work/products/Release"

# Add the extra headers and everything they import from XADMaster.
headers="$products/XADMaster.framework/Versions/A/Headers"
pending="$EXTRA_HEADERS"
while [ -n "$pending" ]; do
	next=""
	for header in $pending; do
		[ -e "$headers/$header" ] && continue
		mkdir -p "$headers/$(dirname "$header")"
		cp "$work/XADMaster/$header" "$headers/$header"
		# Imports are relative to the importing header ("../CSHandle.h" in PDF/).
		directory=$(dirname "$header")
		for included in $(sed -n 's/^#[ \t]*import[ \t]*"\([^"]*\)".*/\1/p' "$work/XADMaster/$header"); do
			resolved=$(cd "$work/XADMaster/$directory/$(dirname "$included")" 2>/dev/null && pwd -P) || continue
			resolved="${resolved#"$(cd "$work/XADMaster" && pwd -P)"}"
			resolved="${resolved#/}"
			path="${resolved:+$resolved/}$(basename "$included")"
			[ -e "$work/XADMaster/$path" ] && next="$next $path"
		done
	done
	pending="$next"
done
# Adding headers invalidates the framework's signature; sign it again (ad hoc, like the
# build did; Xcode signs it once more when it copies it into the app).
codesign --force --sign - "$products/XADMaster.framework"

for framework in XADMaster UniversalDetector; do
	rm -rf "$repository/$framework.framework"
	ditto "$products/$framework.framework" "$repository/$framework.framework"
	echo "$framework.framework: $(lipo -archs "$repository/$framework.framework/$framework")"
done
