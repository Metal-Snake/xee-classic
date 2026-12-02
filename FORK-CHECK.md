# Fork check

Last check: 2026-11-28

Once a month, [CocoaBob/xee](https://github.com/CocoaBob/xee) and
[gco/xee](https://github.com/gco/xee) with all their forks - forks of forks too - plus
[santazhang/xee](https://github.com/santazhang/xee) are checked for work worth taking.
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

## How to check

1. `scripts/fork-check.sh changed` lists every branch that is new or moved since
   `scripts/fork-heads.tsv` (repository, branch, old head or `new`).
2. `scripts/fork-check.sh upstream` lists nothing at the moment: none of the upstream
   repositories has issues enabled or ever had a pull request (`ISSUES` is empty). If one
   of them opens its issues, add it to `ISSUES`.
3. For each new or moved branch, read the new commits:
   `gh api repos/<owner>/<repo>/compare/<old>...<new>`, or, for a new branch,
   `gh api repos/MaddTheSane/xee-1/compare/madds...<owner>:<repo>:<branch>` - most forks
   are based on MaddTheSane's branches, so this shows only their own commits. Most new
   forks have no commits of their own. A quicker first test: if the head is already in our
   history (`git merge-base --is-ancestor <sha> HEAD` after
   `git fetch upstream`), there is nothing new. Never build or run fork code without
   asking.
4. Worth taking: crash and bug fixes in the image loaders and the viewer; support for more
   image or archive formats (e.g. APNG); replacements of deprecated or removed macOS APIs;
   fixes for 64-bit, Apple silicon or Retina; small usability fixes in the spirit of Xee 2.
   Not: work on 32-bit, PowerPC or old macOS versions (this fork needs macOS 12); OpenGL
   drawing (replaced by Metal); pure Xcode project churn or reformatting; features that
   turn Xee 2 into something else.
5. Licence: Xee was released into the public domain by Dag Ågren; Xee Classic's own
   changes are MIT (see LICENSE). The forks carry no
   licence files of their own. The `madds` line by MaddTheSane is already part of this
   fork. For code from other forks, name the source in the commit message; for anything
   larger than a small fix from a fork without a licence, prefer taking the idea and
   writing own code. Bundled libraries keep their own licences (e.g. libpng).
6. Write the findings as `TODO.md` items (naming the source) or into "Decided", update
   "State" below, set "Last check", then `scripts/fork-check.sh snapshot`, and commit all
   three files.

For a full review of every branch (as at the first check), `scripts/fork-check.sh ahead`
lists all branches with commits the fork network root's default branch lacks, newest
first, without cloning.

## State

As of 2026-11-28 (first check, every branch reviewed):

- `scripts/fork-heads.tsv` holds the heads of 98 branches in 41 repositories. They share
  only 17 distinct heads: almost every fork is a plain copy of MaddTheSane's branches.
- Everything worth taking is in `TODO.md` (APNG) or already in this fork; the rest is
  listed under "Decided". From now on only branches that move or appear need reading.
- No pull requests or issues anywhere upstream.

## Decided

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
