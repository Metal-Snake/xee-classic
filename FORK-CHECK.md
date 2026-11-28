# Fork check

Last check: none yet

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
5. Licence: Xee was released into the public domain by Dag Ågren. The forks carry no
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

As of 2026-11-28 (setup, nothing reviewed yet):

- `scripts/fork-heads.tsv` holds the heads of 98 branches in 41 repositories.
- The 98 branches share only 17 distinct heads; 8 of them are already in our history (the
  `madds` line and the master branches). `ahead` lists 56 branches ahead of CocoaBob/xee
  master, and 11 it cannot compare (wiki branches and santazhang/xee, which is not in a
  fork network). Left for the first review:
  - MaddTheSane/xee-1 `aniPNGs` (11 commits, 2018-04-16): APNG support via a patched
    libpng 1.6.34.
  - MaddTheSane/xee-1 `full64Bit` (55 commits, 2018-04-14) and d4rkie/xee `full64Bit`
    (an older state of it): 64-bit work, file type caching, coroutine changes.
  - MaddTheSane/xee-1 `dieFSRef` (1 commit) and `noCSCoroutine` (3 commits, 2017):
    removing XeeFSRef and CSCoroutine.
  - santazhang/xee `mojave` (2018-11): coroutines based on ucontext instead of jmpbuf,
    no QuickTime.framework, x86_64 only.
  - gco/xee and its forks: only `LostXee`, one commit of old code recovered in 2006, and
    the wiki.
- No pull requests or issues anywhere upstream.

## Decided

Nothing yet.
