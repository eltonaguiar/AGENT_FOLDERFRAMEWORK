# gx10 archive-push plan 2026-12-29

## Why this is a separate step
The archive push failed on the first branch because the main repo on gx10 is missing object `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`. That means the archive push cannot safely run from the main repo until we know which local gitdir actually has that object.

## What I know now
- The main repo remotes are still intact:
  - `origin`: `https://github.com/eltonaguiar/AGENT_FOLDERFRAMEWORK.git`
  - `archive`: `https://github.com/eltonaguiar/findtorontoevents_antigravity.ca-archive-2026-05-23`
  - `bundle`: `/home/eaguiar2015/purged_repo_bundles_20261209/AGENT_FOLDERFRAMEWORK.bundle`
- The archive remote already has many refs, including `archive/wt-2557`.
- The main repo does not have `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`.
- `git fsck` on the main repo shows only two dangling commits:
  - `515b732b99a246822986ab0151098d258b4c8cb0`
  - `72acdc8c1a2134706a49e65c9cef623c7dfbef22`
- Neither of those is `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`.

## Chosen order
I will not push the 12 candidate branches from the main repo in parallel. I will not push them at all until I know where `bd588b4598ab2cbec397a17e5da70fd7ed3766b4` lives locally.

The plan is:
1. Find the correct local worktree gitdir for the `findtorontoevents_antigravity.ca` repo on gx10.
2. From that gitdir, check whether `bd588b4598ab2cbec397a17e5da70fd7ed3766b4` exists.
3. If it exists there, push the candidate branches from that gitdir one branch at a time.
4. If a branch fails, stop and report instead of filling the archive remote with partial refs.

## Candidate branches still pending
From the `findtorontoevents_antigravity.ca` worktree repo:
- `fc/2026-12-24-db-sync-export-bound`
- `fix/db-sync-500-window-probe`
- `fix/dsr-tracked-path-over-unreachable`
- `fix/signal-resolution-producer-fix`
- `fix/gha-red-scrape-events-retry`
- `tools/real30-verdict-repro`
- `koda/trial-registry-h199-h200-2026-12-25`
- `koda/trial-registry-h234-h247-2026-12-26`
- `fix/2645-sentinel-consumer-guard`
- `fix/auto-shutdown-sd-zero-tolerance`
- `fix/stale-livelab-warn`
- `fix/vintage-guard-generalise`

## What I am doing now on gx10
I placed two corrected OMP workers on gx10:
- `/tmp/test_push_v5.py` for the archive push from the correct gitdir.
- `/tmp/test_wt_v4.py` for the wt-* cleanup recheck.

Both still need a run decision. I am not running them yet because the correct gitdir is not confirmed.

## wt-* cleanup recheck logic
The wt-* cleanup recheck should not blindly remove worktrees. It should:
- load the archive push report, if one exists
- treat a worktree as pushed if its branch is already on the archive remote
- keep a worktree if its branch is not on the archive remote

That is why the wt-* removal depends on the archive push result, not the other way around.

## What I need from you
- Confirm which gx10 path or worktree is the `findtorontoevents_antigravity.ca` repo, or confirm that the main repo already has the right object and I should recheck that first.
- Or tell me to run the archived-push worker in a safe single-branch probe mode first.
