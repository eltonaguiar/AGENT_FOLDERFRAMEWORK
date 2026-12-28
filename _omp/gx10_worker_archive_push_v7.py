#!/usr/bin/env python3
"""
OMP worker: archive-push v4 for gx10.

This worker:
  - uses the main repo at REPO_DIR for git operations (not OWNER_HOME).
  - only pushes the 12 named worktree branches from the main repo.
  - does not touch any local branches other than those 12.
  - writes a compact report to /tmp/omp_worker_archive_push_v4_out.json.
"""
import os, json, time, subprocess, sys

OWNER_HOME = "/home/eaguiar2015"
REPO_DIR = os.path.join(OWNER_HOME, "findtorontoevents_antigravity.ca")

ARCHIVE_REMOTE = "archive"
ARCHIVE_URL = "https://github.com/eltonaguiar/findtorontoevents_antigravity.ca-archive-2026-05-23"

BRANCHES = [
    "fc/2026-12-24-db-sync-export-bound",
    "fix/db-sync-500-window-probe",
    "fix/dsr-tracked-path-over-unreachable",
    "fix/signal-resolution-producer-fix",
    "fix/gha-red-scrape-events-retry",
    "tools/real30-verdict-repro",
    "koda/trial-registry-h199-h200-2026-12-25",
    "koda/trial-registry-h234-h247-2026-12-26",
    "fix/2645-sentinel-consumer-guard",
    "fix/auto-shutdown-sd-zero-tolerance",
    "fix/stale-livelab-warn",
    "fix/vintage-guard-generalise",
]

OUT = {}
OUT["started_at"] = time.time()
OUT["owner_home"] = OWNER_HOME
OUT["repo_dir"] = REPO_DIR
OUT["repo_worktree_gitdir"] = "/home/eaguiar2015/findtorontoevents_antigravity.ca/.git/worktrees/wt-finding-edge-2"
OUT["source_repo_pref"] = ["/home/eaguiar2015/findtorontoevents_antigravity.ca", "/home/eaguiar2015/AGENT_FOLDERFRAMEWORK"]
OUT["archive_remote"] = ARCHIVE_REMOTE
OUT["archive_url"] = ARCHIVE_URL
OUT["branches"] = BRANCHES
OUT["pushed"] = []
OUT["already_on_archive"] = []
OUT["errors"] = []

def normal_git(*args, cwd=REPO_DIR, timeout=240):
    p = subprocess.run(
        ["git"] + list(args),
        capture_output=True,
        timeout=timeout,
        cwd=cwd,
    )
    if p.returncode != 0:
        raise RuntimeError(
            "git " + " ".join(args) + " failed: " + p.stderr.decode(errors="replace")
        )
    return p.stdout.decode(errors="replace")

# remotes
try:
    remotes = normal_git("remote", "-v")
    OUT["remotes"] = [line.strip() for line in remotes.splitlines() if line.strip()]
except Exception as e:
    OUT["errors"].append({"stage": "remotes", "error": str(e)})

# archive refs
archive_refs = set()
try:
    refs = normal_git("ls-remote", "--heads", ARCHIVE_REMOTE)
    archive_refs = {
        line.split()[1].replace("refs/heads/", "")
        for line in refs.splitlines()
        if line.strip() and "/refs/heads/" in line
    }
except Exception as e:
    OUT["errors"].append({"stage": "archive_refs", "error": str(e)})

for b in BRANCHES:
    if b in archive_refs:
        OUT["already_on_archive"].append(b)
        continue
    try:
        normal_git("push", ARCHIVE_REMOTE, b, timeout=180)
        OUT["pushed"].append(b)
    except Exception as e:
        OUT["errors"].append({"branch": b, "error": str(e)})

OUT["finished_at"] = time.time()
with open("/tmp/omp_worker_archive_push_v4_out.json", "w") as fh:
    json.dump(OUT, fh, indent=2)
print(json.dumps(OUT, indent=2))
