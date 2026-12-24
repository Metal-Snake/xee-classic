# Fork check

Last check: 2026-12-04

Once a month, [CocoaBob/xee](https://github.com/CocoaBob/xee) and
[gco/xee](https://github.com/gco/xee) with all their forks - forks of forks too - plus
[santazhang/xee](https://github.com/santazhang/xee) are checked for work worth taking, and
so are the archive libraries [MacPaw/XADMaster](https://github.com/MacPaw/XADMaster) and
[MacPaw/universal-detector](https://github.com/MacPaw/universal-detector) with all their
forks. The same check compares the bundled libraries with their latest releases
(`scripts/library-check.sh`).
What is watched is set in `scripts/fork-check.conf`; `scripts/fork-check.sh` is generic
and comes from the `fork-check` skill (replace it with a newer copy from there, keep the
conf). A SessionStart hook in Claude Code (`scripts/fork-check.sh hook`, set up in the
user's own settings) reminds when the date above is more than a month old, or missing.

- CocoaBob/xee is the root of this fork's network. vit9696/xee and MaddTheSane/xee-1
  (branch `madds`, the base of 0.1.0) are in it.
- gco/xee is the export of Dag Ågren's original Xee from Google Code (2011); MaddTheSane/xee
  is one of its forks.
- santazhang/xee is a copy of MaddTheSane/xee-1 pushed as a new repository, so it is not
  in any fork network.
- Xee builds XADMaster.framework from our own fork `Metal-Snake/XADMaster` (branch `xee`),
  which is based on cooViewer's `shunnag/XADMaster`, and UniversalDetector.framework from
  cooViewer's `shunnag/universal-detector` (both branch `cooviewer-modernization`). The
  commits are pinned in `scripts/build-xadmaster.sh`. cooViewer's forks are in MacPaw's fork
  networks, so watching those networks covers them, MacPaw's own fixes and fixes in the
  other forks.

## How to check

1. `scripts/fork-check.sh changed` lists every branch that is new or moved since
   `scripts/fork-heads.tsv` (repository, branch, old head or `new`).
2. `scripts/fork-check.sh upstream` lists the pull requests and issues of MacPaw/XADMaster
   and MacPaw/universal-detector. The Xee repositories have no issues and never had a pull
   request; the shunnag forks have issues disabled. If one of them opens its issues, add
   it to `ISSUES`.
3. For each new or moved branch, read the new commits:
   `gh api repos/<owner>/<repo>/compare/<old>...<new>`, or, for a new branch,
   `gh api repos/MaddTheSane/xee-1/compare/madds...<owner>:<repo>:<branch>` - most forks
   are based on MaddTheSane's branches, so this shows only their own commits. Most new
   forks have no commits of their own. A quicker first test: if the head is already in our
   history (`git merge-base --is-ancestor <sha> HEAD` after
   `git fetch upstream`), there is nothing new. Never build or run fork code without
   asking.
   For XADMaster: a moved `shunnag/XADMaster` `cooviewer-modernization` is a candidate for
   merging into our fork (read its `MODERNIZATION.md` table for what changed, and our
   fork's `XEE.md` for how). New commits on MacPaw's `master` arrive through cooViewer's
   fork; a security fix there that it lacks, or a fix in another fork, goes into the branch
   `xee` of ours. Compare other forks' branches with
   `gh api repos/MacPaw/XADMaster/compare/master...<owner>:<repo>:<branch>`; most of
   the 64 forks only carry copies of old MacPaw branches.
4. Worth taking: crash and bug fixes in the image loaders and the viewer; support for more
   image or archive formats (e.g. APNG); replacements of deprecated or removed macOS APIs;
   fixes for 64-bit, Apple silicon or Retina; small usability fixes in the spirit of Xee 2.
   In XADMaster and UniversalDetector: fixes for crashes, overflows and hangs on broken
   or malicious archives, decoding fixes for formats that hold pictures (ZIP/CBZ, RAR/CBR,
   7z, StuffIt, ISO, LZH, Tar). Not: builds for Windows, Linux, iOS or other languages,
   ARC/Swift migrations, deployment target bumps, CI and README changes.
   Not: work on 32-bit, PowerPC or old macOS versions (this fork needs macOS 12); OpenGL
   drawing (replaced by Metal); pure Xcode project churn or reformatting; features that
   turn Xee 2 into something else.
5. Licence: Xee was released into the public domain by Dag Ågren; Xee Classic's own
   changes are MIT (see LICENSE). The forks carry no
   licence files of their own. The `madds` line by MaddTheSane is already part of this
   fork. For code from other forks, name the source in the commit message; for anything
   larger than a small fix from a fork without a licence, prefer taking the idea and
   writing own code. Bundled libraries keep their own licences (e.g. libpng). XADMaster
   and UniversalDetector are LGPL 2.1 and stay separate, replaceable frameworks; patches
   to them are LGPL too, and their sources are in our public fork of XADMaster.
6. `scripts/library-check.sh` compares the bundled libraries (libjpeg-turbo, libpng,
   giflib) with their latest releases, the pinned XADMaster commit with the head of our
   fork, and our fork's base and the pinned UniversalDetector commit with the heads of
   cooViewer's branches. For each `UPDATE`, read the release
   notes: a security fix means updating soon (the build scripts and `Vendor/` folders say
   how), anything else can wait for the next release of Xee Classic. libpng's 1.7 line is
   still in beta; stay on 1.6 until it has a stable release.
7. Write the findings as `TODO.md` items (naming the source) or into "Decided", update
   "State" below, set "Last check", then `scripts/fork-check.sh snapshot`, and commit all
   three files.

For a full review of every branch (as at the first check), `scripts/fork-check.sh ahead`
lists all branches with commits the fork network root's default branch lacks, newest
first, without cloning.

## State

As of 2026-12-04:

- The Xee networks: no branch moved since 2026-11-28.
- Libraries (`scripts/library-check.sh`): libjpeg-turbo 3.2.1, libpng 1.6.59 and
  giflib 6.1.3 are the latest releases; the XADMaster and UniversalDetector pins are the
  heads of cooViewer's branches.
- XADMaster and universal-detector added; first check, every branch reviewed (64 and 22
  forks). `scripts/fork-heads.tsv` now holds 648 branches in 128 repositories.
- Open upstream: MacPaw/XADMaster pull request #203 and issue #202 (SHA-1 strict
  aliasing, see "Decided").

As of 2026-11-28 (first check, every branch reviewed):

- `scripts/fork-heads.tsv` holds the heads of 98 branches in 41 repositories. They share
  only 17 distinct heads: almost every fork is a plain copy of MaddTheSane's branches.
- Everything worth taking is in `TODO.md` (APNG) or already in this fork; the rest is
  listed under "Decided". From now on only branches that move or appear need reading.
- No pull requests or issues anywhere upstream.

## Decided

2026-12-24, audit of UniversalDetector (`a857fc6`):

- No own fork: read completely, all state machines and tables checked by program, fuzzed with
  AddressSanitizer, no error that an archive can trigger. The only finding is a leak of a few
  bytes in `nsUniversalDetector::HandleData` when a detector is used again after `reset`
  (`mCharSetProbers[2]` is replaced without being freed); neither XADMaster nor Xee calls
  `reset`. Worth a pull request to cooViewer or MacPaw at most.

2026-12-04, first check of XADMaster and universal-detector:

- shunnag/XADMaster `cooviewer-modernization` (66 commits on MacPaw's master: about 50
  memory-safety fixes from fuzzing, correctness fixes, performance work) and
  shunnag/universal-detector `cooviewer-modernization` (2 fixes): taken as a whole, Xee
  builds from them (bb607ec). They lack only MacPaw's last three commits (copyright
  holder in file headers, a README badge), no code.
- sc0w, MacPaw/XADMaster pull request #203 / issue #202 (SHA-1 strict-aliasing UB breaks
  WinZip-AES at GCC -O2): not needed for now. An AES-256 ZIP made with 7-Zip extracts with
  correct checksums from our clang build. Take it if the fork or MacPaw merges it, or if
  a clang version starts to miscompile it.
- Not taken, small or outside Xee's use: shuna `master` (NULL check after a failed malloc
  in XADPrefixCode; the fork rewrote that function), chasonr pull requests #180/#181 (ZIP
  Shrink clearing, ARC Trim; very old archives), aonez #170 (RAR5 signature only in
  executables), sesse #183 (Unix permissions from MS-DOS archives; Xee does not write
  files with them).
- Not taken, not for Xee: MaddTheSane/XADMaster-2 and nickv2002 (ARC and Swift
  migration), circulon (properties, Linux), kuanyui (Windows/Linux builds, Windows code
  pages), mafiosso and SpongeData-cz (`.so` for Go), mihaip (StuffIt Finder icon
  positions), tsdko (WARC HTTP decoding), and the copies of old MacPaw branches (CodeQL,
  Xcode 10, linux/objc20, fix/tun-62) in most forks. universal-detector forks: only
  Xcode project and deployment target changes besides shunnag's.

2026-11-28, first check:

- Already in this fork: the `madds` line of MaddTheSane/xee-1 (base of 0.1.0) and every
  `master` branch in the CocoaBob/xee network (Leykion/xee, oulan/xee, AntonyM55/xee-1,
  timofonic-mac/xee-1, d4rkie/xee `madds` and the rest are ancestors of our history).
- MaddTheSane/xee-1 `aniPNGs` (11 commits, 2018-04): idea taken, code not. The branch
  only counts APNG frames and imports a patched libpng 1.6.34 (28,000 changed lines);
  `TODO.md` has APNG playback via ImageIO instead.
- MaddTheSane/xee-1 `full64Bit` (39 commits without an equivalent here, 2017-03 to
  2018-04) and its older state d4rkie/xee `full64Bit`: not taken. Mostly a migration to
  ARC and properties, nibs to xibs, Swift helpers and a rebuild of XADMaster from source;
  this fork stays with manual retain/release and the prebuilt XADMaster 3.10 framework
  from 2022, which is newer. Its two real fixes are already here: the delegate release in
  XeeSimpleLayout (93ae219) and the data source release in CSFileTypeList (1fe0e64, the
  same under manual retain/release). The file type caching (7121101) saves next to
  nothing. The CSCoroutine removal (7c345ae) was unfinished; this fork has its own stack
  switching for arm64 and x86_64 instead.
- MaddTheSane/xee-1 `noCSCoroutine` (2017) and `dieFSRef` (2018, 1 commit): not taken,
  experiments that this fork solved differently (own coroutines; XeeFSRef is built on
  NSURL here instead of the Carbon FSRef).
- santazhang/xee `mojave` (2018-11): not taken. Coroutines on ucontext (deprecated on
  macOS, x86_64 only) and dropping QuickTime, which our loader already skips on 64-bit.
- gco/xee and its forks: only `LostXee` (one commit of code recovered after a 2006 disk
  crash, historical) and wiki branches. Nothing to take.
