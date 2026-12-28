# gx10 bad-archive-object check 2026-12-29

## Bad object
- `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`

## What I found on gx10
- The object is missing from the local main repo.
- `git cat-file -t bd588b4598ab2cbec397a17e5da70fd7ed3766b4` says `fatal: git cat-file: could not get object info`.
- `git show bd588b4598ab2cbec397a17e5da70fd7ed3766b4` says `fatal: bad object bd588b4598ab2cbec397a17e5da70fd7ed3766b4`.
- `git rev-list --objects --all` on the main repo does not list it.
- `git fsck` on the main repo found only these dangling items:
  - `dangling commit 515b732b99a246822986ab0151098d258b4c8cb0`
  - `dangling commit 72acdc8c1a2134706a49e65c9cef623c7dfbef22`
- The bad object is not one of those dangling commits.
- The old pack inventory on gx10 still shows the three main repo packs:
  - `pack-a936938d30a675cfb0b9816b8a83f685c31697f9.pack` 346458 bytes
  - `pack-4b8b817823aff195a69b2e6d9601d13e3ddcf17a.pack` 512140 bytes
  - `pack-fe95be88f4773bfe68d150a7d47293f1e38d587c.pack` 719204 bytes
- Loose objects: 83
- Total object refs on main repo: 1129

## What this means
- The archive push fails because the branch `fc/2026-12-24-db-sync-export-bound` needs an object that the main repo does not have locally.
- Pushing blindly in parallel would likely create partial refs on the archive remote.
- I did not push the remaining 11 candidate branches.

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

## Pending action
- Find the correct local source for `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`.
- Possible source: a linked worktree gitdir for the `findtorontoevents_antigravity.ca` repo, not the main repo.
- I started one scan on gx10 for that object across the `wt-finding-edge-2` worktree repo, but that scan timed out. I will not repeat a full repo scan in the foreground until I know which gitdir is the right one.

## flag_predictor question
- `/home/eaguiar2015/flag_predictor` does not exist on gx10.
- `/home/eaguiar2015/flag_predictor.git` does not exist on gx10.
- No `wt-*-flag` or `wt-*-fx` worktree directories exist on gx10.
- Only `/home/eaguiar2015/.fx` and `/home/eaguiar2015/.dotnet/corefx` exist by name.
- So if you meant a repo called `flag_predictor`, it is not present on gx10 in any obvious form.

## What I need
- Confirm whether `flag_predictor` is a separate repo, a different worktree, or a different machine.
- If it is on gx10, give the path or the worktree branch name.
