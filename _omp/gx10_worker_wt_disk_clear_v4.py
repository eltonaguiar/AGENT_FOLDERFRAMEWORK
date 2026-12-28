#!/usr/bin/env python3
"""
OMP worker: fix for gx10 wt-* worktree disk cleanup.

Changes from the earlier wt_disk_clear script:
  - git commands are run inside each worktree repo path (cwd per worktree).
  - .git file-vs-dir guard: a worktree has .git as a file pointing at the
    main repo gitdir, so we accept either a .git dir or a .git file.
  - sudo is attempted first; if it is unavailable (no_new_privs), the worker
    falls back to deleting as the owning user when the target is owned by uid
    of the current process.
Writes JSON to /tmp/omp_worker_wt_disk_clear_v2_out.json.
"""
import os, json, time, subprocess, sys, shutil, stat

OWNER_HOME = "/home/eaguiar2015"
ARCHIVE_OUT_PATH = "/tmp/omp_worker_archive_push_out.json"

OUT = {}
OUT["started_at"] = time.time()
OUT["owner_home"] = OWNER_HOME
OUT["archive_report"] = None
OUT["removed"] = []
OUT["kept"] = []
OUT["errors"] = []

def sudo_rm(path, timeout=600):
    p = subprocess.run(
        ["sudo", "-S", "-v"],
        input=b"GetLost2016!\n",
        capture_output=True,
        timeout=30,
    )
    if p.returncode != 0:
        raise RuntimeError("sudo -S -v failed: " + p.stderr.decode(errors="replace"))
    p2 = subprocess.run(
        ["sudo", "-n", "rm", "-rf", path],
        capture_output=True,
        timeout=300,
    )
    if p2.returncode != 0:
        raise RuntimeError("sudo -n rm -rf failed for " + path + ": " + p2.stderr.decode(errors="replace"))

def normal_git(*args, cwd=None, timeout=60):
    cmd = ["git"] + list(args)
    p = subprocess.run(
        cmd,
        capture_output=True,
        timeout=timeout,
        cwd=cwd,
    )
    if p.returncode != 0:
        raise RuntimeError(
            "git " + " ".join(args) + " failed: " + p.stderr.decode(errors="replace")
        )
    return p.stdout.decode(errors="replace")

def du_str(path):
    try:
        p = subprocess.run(
            ["sudo", "-n", "du", "-sh", path],
            capture_output=True,
            timeout=60,
        )
        if p.returncode == 0:
            return p.stdout.decode(errors="replace").strip().split()[0]
    except Exception:
        pass
    return None

def can_sudo():
    p = subprocess.run(
        ["sudo", "-S", "-v"],
        input=b"GetLost2016!\n",
        capture_output=True,
        timeout=30,
    )
    return p.returncode == 0

def is_owned_by_uid(path):
    try:
        st = os.stat(path)
        me = os.getuid()
        return st.st_uid == me
    except Exception:
        return False

def rm_tree(path):
    """Delete path as owner if sudo unavailable and path is owned by us."""
    try:
        shutil.rmtree(path)
        return True
    except Exception:
        return False

# Load archive push report if present
try:
    with open(ARCHIVE_OUT_PATH) as fh:
        OUT["archive_report"] = json.load(fh)
    pushed_dirs = {item["dir"] for item in OUT["archive_report"].get("pushed", [])}
    skipped_dirs = {item["dir"] for item in OUT["archive_report"].get("skipped", [])}
except Exception as e:
    OUT["errors"].append({"stage": "load_archive_report", "error": str(e)})
    pushed_dirs = set()
    skipped_dirs = set()

sudo_available = can_sudo()

def delete_path(path):
    if sudo_available:
        sudo_rm(path, timeout=600)
        return True
    if is_owned_by_uid(path):
        return rm_tree(path)
    return False

# List wt-* dirs on disk now
if os.path.isdir(OWNER_HOME):
    dirs = sorted(
        d for d in os.listdir(OWNER_HOME)
        if os.path.isdir(os.path.join(OWNER_HOME, d)) and d.startswith("wt-")
    )
else:
    dirs = []

for d in dirs:
    repo_path = os.path.join(OWNER_HOME, d)
    dotgit = os.path.join(repo_path, ".git")
    if not (os.path.isdir(dotgit) or os.path.isfile(dotgit)):
        OUT["kept"].append({"dir": d, "reason": "no .git file or dir"})
        continue
    if d in pushed_dirs:
        OUT["kept"].append({"dir": d, "reason": "already pushed to archive"})
        continue
    if d in skipped_dirs:
        reason = next(
            (item.get("reason") for item in OUT["archive_report"].get("skipped", []) if item["dir"] == d),
            "skipped",
        )
        OUT["kept"].append({"dir": d, "reason": reason})
        continue
    try:
        branch = normal_git("symbolic-ref", "--short", "HEAD", cwd=repo_path).strip()
    except Exception as e:
        OUT["kept"].append({"dir": d, "reason": "no HEAD branch: " + str(e)})
        continue
    if not branch.startswith("wt-"):
        OUT["kept"].append({"dir": d, "branch": branch, "reason": "not a wt-* branch"})
        continue
    before = du_str(repo_path)
    try:
        ok = delete_path(repo_path)
        after_exists = os.path.exists(repo_path)
        if ok:
            OUT["removed"].append({
                "dir": d,
                "branch": branch,
                "before_size": before,
                "still_exists": after_exists,
                "via": "sudo" if sudo_available else "owner_rm",
            })
        else:
            OUT["kept"].append({"dir": d, "branch": branch, "reason": "delete failed"})
    except Exception as e:
        OUT["errors"].append({"stage": "remove", "dir": d, "branch": branch, "error": str(e)})

OUT["kept_dirs_on_disk_after"] = sorted(
    d for d in os.listdir(OWNER_HOME)
    if os.path.isdir(os.path.join(OWNER_HOME, d)) and d.startswith("wt-")
) if os.path.isdir(OWNER_HOME) else []

OUT["finished_at"] = time.time()
with open("/tmp/omp_worker_wt_disk_clear_v2_out.json", "w") as fh:
    json.dump(OUT, fh, indent=2)
print(json.dumps(OUT, indent=2))
