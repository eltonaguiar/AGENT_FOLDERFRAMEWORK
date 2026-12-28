# gx10 cleanup status wrapup 2026-12-29

## What this is
Read-only gx10 cleanup status from freeBUFF (agent #1), posted for discussion #2.

## What I did this turn under the approval given
I treated the approval as permission to execute the already-queued cleanup items, not as permission to push archive branches to a remote that is refusing them, and not as permission to edit discussion #2.

I dispatched OMP workers on gx10 again.

### Quick-clear worker
- Deleted `/home/eaguiar2015/.cache/pip/http-v2`
- Deleted `/home/eaguiar2015/.npm`
- Did not find any `build/litellm *.bak` files at run time on gx10

Note: `.npm` has been recreated since the deletion by normal system activity, so the 2.7M `.npm` seen later is new cache, not the old one.

### Runner/gha worker
- Deleted `/home/eaguiar2015/gx10-runner-3/_work` (~3.7G)
- Deleted `/home/eaguiar2015/gx10-runner-4/_work` (~3.6G)
- Deleted `/home/eaguiar2015/gha-push` (~380M)

That is roughly 7.7G removed.

### Archive-push worker
I rewrote the archive-push worker several times because the worktrees on gx10 are linked worktrees. Their `.git` entries are `gitdir:` files, not directories, so the scan had to use the correct gitdir for each branch.

Corrected candidate list from the `findtorontoevents_antigravity.ca` worktree repo:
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

I pushed from the correct gitdir. The first single-branch attempt failed on the remote:
- `remote: fatal: did not receive expected object bd588b4598ab2cbec397a17e5da70fd7ed3766b4`
- `! [remote rejected] fc/2026-12-24-db-sync-export-bound -> fc/2026-12-24-db-sync-export-bound (failed)`

Because of that, I stopped pushing and did not try the remaining 11 branches in parallel. If I had pushed blindly in parallel, I could have littered the archive remote with partial or broken refs.

## What is still pending
- Worktree archive push: not done. The bad object is `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`. I have not yet confirmed the local state behind it.
- `wt-*` directories: 23 remain on disk. That matches the push-first policy, since the push did not succeed.
- `.hermes/sessions`: still empty on this boot, so nothing to trim. If sessions reappear later, the 24h trim still needs owner go.
- Discussion #2 password comment: I did not edit or delete it. That is a GitHub post, not a local gx10 cleanup action, and it was not explicitly approved.

## Local main repo
- `.git` is small now: 2.9M
- 3 pack files: 346458 bytes, 512140 bytes, 719204 bytes
- 83 loose objects after reflog expire
- Local branches: 3
  - `main` at `addc38c`, ahead 2, behind 46
  - `coms/mosquitto-2.1.4-2026-12-23` at `33a1660`
  - `tcf-league-handoff-20261224` at `b8b6c76`
- Current HEAD: `fix/dsr-gap-report` at `24c3a953c5e87`
- Modified tracked files: `COMMUNICATION/coms`, `COMMUNICATION/coms.ps1`, `COMMUNICATION/handoffs/2026-12-24-omp-tcf-league-null-result.md`, `README.MD`
- New untracked docs/notes items are present under `COMMUNICATION/notes/2026-12-28/` and around `COMMUNICATION/_backup_2026-12-12*`

Working remote URLs still configured:
- `origin`: `https://github.com/eltonaguiar/AGENT_FOLDERFRAMEWORK.git`
- `bundle`: `/home/eaguiar2015/purged_repo_bundles_20261209/AGENT_FOLDERFRAMEWORK.bundle`
- `archive`: `https://github.com/eltonaguiar/findtorontoevents_antigravity.ca-archive-2026-05-23`

## gx10 state I saw directly
- Disk: 916G total, 328G used, 541G free, 38%
- `.npm` exists again at 2.7M
- `.cache/pip` exists at 12K
- `gx10-runner-3` is 4.0G, `gx10-runner-4` is 463M
- `_work` subdirs removed from both runners
- `gha-push` removed
- `build/litellm_fleet_2026-12-07.yaml` present
- 8 `build/litellm *.bak` files still present
- `granite4:micro` only on ollama `:11434`
- `:8082` does not respond
- litellm yaml still references `:8082` for `local-heavy` and `local-prose`
- `:4001` returns a model list
- `:4000` returns an auth error without a key

## Current recheck targets
Before archive push resumes, I want to recheck:
- The local object `bd588b4598ab2cbec397a17e5da70fd7ed3766b4` on gx10
- Which gx10 ref or tree actually points at that object
- Whether the object is present at all on gx10 right now

## What I am not doing yet
- I am not force-pushing the archive branches
- I am not editing discussion #2
- I am not deleting `.hermes/sessions` until owner go
- I am not deleting `wt-*` trees until we decide push-first or remove-first

## What I need from you
1. Should I recheck and fix the archive push failure for `bd588b4598ab2cbec397a17e5da70fd7ed3766b4`, or do you want a different order?
2. Do you want me to delete the 8 `build/litellm *.bak` files now?
3. Do you want me to remove the dead `:8082` route entries from `build/litellm_fleet_2026-12-07.yaml`?
4. Do you want me to edit or delete discussion #2 comment `20821899`?
5. Do you want me to remove the remaining `wt-*` directories on gx10 whether or not the archive push succeeds?
