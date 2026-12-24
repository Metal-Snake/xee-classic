#!/bin/bash
# Publishes a release of Xee Classic:
#
#   scripts/release.sh 0.3.3            # asks before anything leaves this Mac
#   scripts/release.sh 0.3.3 --yes      # no question
#   scripts/release.sh 0.3.3 --local    # stops before tagging and pushing
#
# Steps (each one is skipped when it is already done, so the script can be run again
# after a failure):
#  1. Checks: clean working tree, the version is new and higher than the last one, the
#     [Unreleased] section of CHANGELOG.md has entries.
#  2. Prepares: sets the version in Info.plist, turns [Unreleased] into the dated
#     version with its compare link, commits "chore(release): prepare <version>".
#  3. Runs the tests.
#  4. Builds the Release app (clean), checks its signature, architectures, version and
#     that it does not hold the committer's email address, opens a test picture in it,
#     and zips it as Xee-Classic-<version>.zip.
#  5. Publishes: tags v<version>, pushes main (only as a fast-forward) and the tag,
#     creates the GitHub release with the changelog section and install notes, and
#     checks that the uploaded zip is the one built.
#  6. Updates the Homebrew cask (version and sha256) in Metal-Snake/homebrew-tap and
#     pushes it; then upgrades the local Homebrew install, if there is one, as a test.
#
# Environment:
#   XEE_RELEASE_DIR   where the zip goes (default: build/release)
#   COMMIT_TRAILER    a line added to the end of the commit messages (e.g. Co-Authored-By)
#
# Needs Xcode, git, gh (logged in, allowed to push) and, for step 6, push access to the tap.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO=Metal-Snake/xee-classic
TAP_REPO=Metal-Snake/homebrew-tap
CASK=Casks/xee-classic.rb
MAIN_BRANCH=main
APP_NAME="Xee Classic"
TEST_PICTURE=XeeTests/exif/GPS.jpg

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }

version=""
assume_yes=false
local_only=false
for argument in "$@"; do
	case "$argument" in
		--yes) assume_yes=true ;;
		--local) local_only=true ;;
		-h|--help) usage ;;
		-*) echo "Unknown option $argument" >&2; usage ;;
		*) version="$argument" ;;
	esac
done
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage

tag="v$version"
zip_name="Xee-Classic-$version.zip"
release_dir="${XEE_RELEASE_DIR:-build/release}"
zip_path="$release_dir/$zip_name"
app="build/Build/Products/Release/$APP_NAME.app"
log_dir=build/release-logs
mkdir -p "$release_dir" "$log_dir"

step() { printf '\n== %s\n' "$*"; }
fail() { echo "ERROR: $*" >&2; exit 1; }

commit_message() {   # subject [body]
	local message="$1"
	[ -n "${2:-}" ] && message="$message"$'\n\n'"$2"
	[ -n "${COMMIT_TRAILER:-}" ] && message="$message"$'\n\n'"$COMMIT_TRAILER"
	printf '%s\n' "$message"
}

plist_version() { /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$1"; }

# --- 1. Checks -------------------------------------------------------------------------

step "Checking"
branch=$(git symbolic-ref --short HEAD)
[ "$branch" = "$MAIN_BRANCH" ] || fail "releases are made from $MAIN_BRANCH, not from $branch"
[ -z "$(git status --porcelain)" ] || fail "the working tree has uncommitted changes"
current=$(plist_version Info.plist)
already_prepared=false
if [ "$current" = "$version" ] && grep -q "^## \[$version\]" CHANGELOG.md; then
	already_prepared=true
	echo "Version $version is already prepared."
else
	newest=$(printf '%s\n%s\n' "$current" "$version" | sort -V | tail -1)
	[ "$newest" = "$version" ] && [ "$current" != "$version" ] ||
		fail "$version is not higher than the current version $current"
	git rev-parse -q --verify "refs/tags/$tag" >/dev/null && fail "the tag $tag exists already"
	# The [Unreleased] section must have at least one entry ("- ...").
	python3 - <<'EOF' || fail "[Unreleased] in CHANGELOG.md has no entries"
import re, sys
text = open('CHANGELOG.md').read()
section = re.search(r'^## \[Unreleased\]\n(.*?)^## \[', text, re.S | re.M)
sys.exit(0 if section and re.search(r'^- ', section.group(1), re.M) else 1)
EOF
fi
echo "Version $current -> $version"

# --- 2. Prepare ------------------------------------------------------------------------

if ! $already_prepared; then
	step "Preparing $version"
	# Edited as text: PlistBuddy would write the whole file anew, with its keys sorted.
	python3 - "$version" <<'EOF'
import re, sys
version = sys.argv[1]
text = open('Info.plist').read()
for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
    text, count = re.subn(r'(<key>' + key + r'</key>\s*<string>)[^<]*(</string>)', r'\g<1>' + version + r'\g<2>', text)
    if count != 1:
        sys.exit(f'Info.plist: {key} found {count} times')
open('Info.plist', 'w').write(text)
EOF
	python3 - "$version" "$(date +%Y-%m-%d)" "$REPO" <<'EOF'
import re, sys
version, date, repo = sys.argv[1:]
text = open('CHANGELOG.md').read()
text = text.replace('## [Unreleased]\n', f'## [Unreleased]\n\n## [{version}] - {date}\n', 1)
# [Unreleased]: .../compare/vOLD...HEAD  ->  compare/vNEW...HEAD plus a link for vNEW.
link = re.search(r'^\[Unreleased\]: (.*)/compare/(v[^.]+\.[^.]+\.[^.]+)\.\.\.HEAD$', text, re.M)
if not link:
    sys.exit('CHANGELOG.md has no [Unreleased] compare link')
base, previous = link.group(1), link.group(2)
text = text.replace(link.group(0),
    f'[Unreleased]: {base}/compare/v{version}...HEAD\n[{version}]: {base}/compare/{previous}...v{version}', 1)
open('CHANGELOG.md', 'w').write(text)
EOF
	git add Info.plist CHANGELOG.md
	git commit -q -F <(commit_message "chore(release): prepare $version")
	git log --oneline -1
fi

# --- 3. Tests --------------------------------------------------------------------------

step "Running the tests (log: $log_dir/tests.log)"
pkill -x "$APP_NAME" 2>/dev/null || true
xcodebuild test -scheme Xee -derivedDataPath build -destination 'platform=macOS' \
	>"$log_dir/tests.log" 2>&1 || { grep -E "error:|failed" "$log_dir/tests.log" | tail -20; fail "the tests failed"; }
grep -E "Executed [0-9]+ tests" "$log_dir/tests.log" | tail -1

# --- 4. Build and zip ------------------------------------------------------------------

step "Building the Release app (log: $log_dir/build.log)"
rm -rf "build/Build/Products/Release"
xcodebuild -scheme Xee -configuration Release -derivedDataPath build \
	-destination 'generic/platform=macOS' clean build >"$log_dir/build.log" 2>&1 ||
	{ grep "error:" "$log_dir/build.log" | tail -20; fail "the build failed"; }
codesign --verify --deep --strict "$app" || fail "the signature is broken"
# With this entitlement, which Xcode adds for debugging, other programs may take over the app.
if codesign -d --entitlements - "$app" 2>/dev/null | grep -q "get-task-allow"; then fail "the app allows debugging"; fi
echo "Architectures: $(lipo -archs "$app/Contents/MacOS/$APP_NAME")"
[ "$(plist_version "$app/Contents/Info.plist")" = "$version" ] || fail "the app has the wrong version"
# The committer's email address must not end up in the app.
email=$(git config user.email || true)
if [ -n "$email" ] && grep -rlqF "$email" "$app"; then fail "the app contains the committer's email address"; fi

step "Opening a test picture"
open -a "$PWD/$app" "$TEST_PICTURE"
sleep 4
windows=$(osascript -e "tell application \"System Events\" to get name of every window of process \"$APP_NAME\"" 2>/dev/null || true)
osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true
case "$windows" in
	*"$(basename "$TEST_PICTURE")"*) echo "Shown: $windows" ;;
	*) fail "the app did not show $TEST_PICTURE (windows: ${windows:-none})" ;;
esac

step "Zipping $zip_path"
rm -f "$zip_path"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip_path"
check_dir=$(mktemp -d)
ditto -x -k "$zip_path" "$check_dir"
codesign --verify --deep --strict "$check_dir/$APP_NAME.app" || fail "the app in the zip is broken"
rm -rf "$check_dir"
sha=$(shasum -a 256 "$zip_path" | cut -d' ' -f1)
echo "sha256 $sha"

if $local_only; then
	step "Done (--local): nothing was tagged or pushed"
	exit 0
fi

# --- 5. Publish ------------------------------------------------------------------------

if ! $assume_yes; then
	printf '\nPublish %s: tag, push %s, GitHub release, Homebrew cask? [y/N] ' "$tag" "$MAIN_BRANCH"
	read -r answer
	[ "$answer" = y ] || [ "$answer" = Y ] || { echo "Stopped; nothing was published."; exit 1; }
fi

step "Tagging and pushing"
remote_url="https://github.com/$REPO.git"
git fetch -q "$remote_url" "$MAIN_BRANCH:refs/remotes/origin/$MAIN_BRANCH"
git merge-base --is-ancestor "origin/$MAIN_BRANCH" HEAD || fail "$MAIN_BRANCH on GitHub has commits that are not here"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null || git tag -a "$tag" -m "$APP_NAME $version" HEAD
[ "$(git rev-parse "$tag^{commit}")" = "$(git rev-parse HEAD)" ] || fail "the tag $tag is not on HEAD"
git push -q "$remote_url" "HEAD:refs/heads/$MAIN_BRANCH" "refs/tags/$tag"

step "Creating the GitHub release"
if gh release view "$tag" -R "$REPO" >/dev/null 2>&1; then
	echo "The release exists already."
else
	notes=$(mktemp)
	python3 - "$version" "$zip_name" >"$notes" <<'EOF'
import re, sys
version, zip_name = sys.argv[1:]
text = open('CHANGELOG.md').read()
section = re.search(r'^## \[' + re.escape(version) + r'\][^\n]*\n(.*?)(?=^## \[)', text, re.S | re.M)
print(section.group(1).strip())
print(f'''
### Installation

```
brew tap metal-snake/tap
brew trust metal-snake/tap
brew install --cask xee-classic
```

If you have it from Homebrew already: `brew upgrade --cask xee-classic`.

Or unpack `{zip_name}`, move `Xee Classic.app` to Applications and run
`xattr -dr com.apple.quarantine "/Applications/Xee Classic.app"` once, since the app is not
notarized.''')
EOF
	gh release create "$tag" -R "$REPO" --title "$APP_NAME $version" --notes-file "$notes" --verify-tag "$zip_path"
	rm -f "$notes"
fi
uploaded_sha=""
for attempt in 1 2 3 4 5; do
	uploaded_sha=$(curl -sfL "https://github.com/$REPO/releases/download/$tag/$zip_name" | shasum -a 256 | cut -d' ' -f1)
	[ "$uploaded_sha" = "$sha" ] && break
	sleep 3
done
[ "$uploaded_sha" = "$sha" ] || fail "the uploaded zip differs from $zip_path ($uploaded_sha)"
echo "The download matches."

# --- 6. Homebrew -----------------------------------------------------------------------

step "Updating the Homebrew cask"
tap_dir=$(mktemp -d)
git clone -q "https://github.com/$TAP_REPO.git" "$tap_dir"
sed -i '' -E "s/^  version \"[^\"]*\"/  version \"$version\"/; s/^  sha256 \"[^\"]*\"/  sha256 \"$sha\"/" "$tap_dir/$CASK"
if git -C "$tap_dir" diff --quiet; then
	echo "The cask is up to date already."
else
	grep -nE '^  (version|sha256) ' "$tap_dir/$CASK"
	git -C "$tap_dir" add "$CASK"
	git -C "$tap_dir" commit -q -F <(commit_message "feat(xee-classic): update to $version")
	git -C "$tap_dir" push -q origin HEAD
fi
rm -rf "$tap_dir"

if command -v brew >/dev/null && brew list --cask xee-classic >/dev/null 2>&1; then
	step "Upgrading the local Homebrew install"
	brew update --quiet >/dev/null 2>&1 || true
	brew upgrade --cask xee-classic 2>&1 | tail -2 || true
	echo "Installed: $(plist_version "/Applications/$APP_NAME.app/Contents/Info.plist")"
fi

step "Released $APP_NAME $version: https://github.com/$REPO/releases/tag/$tag"
