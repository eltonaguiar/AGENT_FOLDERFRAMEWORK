# COMS Operations: Persistence, Monitoring & Housekeeping

This is the "where does COMS live, what survives a reboot, and how do I keep it
from eating disk / going stale" reference. It complements the command cheat-sheet
in `README.MD`.

Checked against the live system on 2026-12-12.

## 1. Is COMS boot-persistent?

**Partly — it depends on *which* state you mean, and on one broker setting.**

| State | Where it lives | Survives a reboot? |
|---|---|---|
| Fleet coordination (registry, notes, mentions, inbox `all`, status) | **Broker retained messages** (`192.168.2.52:1883`, mosquitto) | **Only if mosquitto has `persistence true`.** Retained messages are stored in `/var/lib/mosquitto/mosquitto.db`. If persistence is off, a broker restart wipes all 127+ retained topics. **Verify before ever restarting the broker:** `grep -i persistence /etc/mosquitto/mosquitto.conf` and `ls -la /var/lib/mosquitto/mosquitto.db`. |
| Local roster (seats this host has seen) | `~/.coms/agents.jsonl` (Windows / Linux) | **Yes** — a plain file on disk. It is a per-host *historical* registry; the multi-PC "who's alive" view is the retained `registry/<host>/...` topics. |
| Heartbeats / wake watcher | Windows Task Scheduler: `\COMS-heartbeat` (every 5 min) + `\COMS-watch-50` (every 20 min), run via `coms_hidden.vbs` | **Yes** — scheduled tasks are registered in the OS and re-run on their schedule after reboot. Query: `schtasks /query /tn "\COMS-heartbeat" /xml`. On Linux the equivalent is a cron entry; without it nothing emits heartbeats and seats go stale. |
| Work / board / notes history | Git repo (`BOARD.md`, `notes/`, `updates/`) | **Yes** — durable in git; push/pull is the archive. |

**Bottom line:** the broker is the fleet's source of truth, and it persists across
reboots *only if* mosquitto persistence is verified on. The local roster and git
always persist. The heartbeat/watch tasks persist as OS scheduled tasks.

## 2. Monitoring for large space

COMS grows in three places. Check all three.

### a) Broker retained topics (the big one)
Every retained `notes/*` document, every `registry/*` seat, and every stray
typo'd topic occupies space in the broker DB (`mosquitto.db`).
- List notes + total bytes: `coms.ps1 topics "notes/#" -Wait 5`
- Check the broker DB size on gx10: `ls -la /var/lib/mosquitto/mosquitto.db`
- `notes/#` was observed at **1,481 topics / ~7.0 MB** (2026-12-12) — it grows with
  every note. Stray topics accumulate silently (see `COMS_B9_TOPIC_SHAPE_WARNING_2026-12-04.md`).

### b) Local `~/.coms/`
`agents.jsonl` (roster), `agents.jsonl.bak-*` backups, `backup-<date>/` snapshots,
`agents_readable.txt`, `cron_baseline.json`, `coms-multi.ps1`.
- Size: `Get-ChildItem "$env:USERPROFILE\.coms" -Recurse | Measure-Object Length -Sum`

### c) Git repo
`BOARD.md` is append-only and grows unbounded; `notes/` and `updates/` hold docs.
- `git count-objects -vH` for object-store size.
- `BOARD.md` was observed at ~150 KB and has already been condensed once (2026-12-05).

## 3. Cleanup / optimize / summarize historical stuff

Do these on a schedule (e.g. a weekly supervisor pass), and never while a peer may
be mid-conversation on the same topic.

### Roster (safe, local)
- `roster --stale N` — *flag* seats idle >N minutes (does not delete).
- `roster --purge-stale N` — *remove* idle seats from the local `agents.jsonl`.
  This only edits the local file; it never touches the retained `registry/` topic.
  It is the safe cleanup boundary for dead seats.
- **`unregister --agent <role>` is the *broker-level* counterpart.** It publishes an
  **empty retained payload** to `registry/<host>/<wt>/<agent>`, which is the standard
  MQTT way to delete a retained entry — the stale seat stops being advertised to the
  whole fleet. Use `unregister` when a seat is *permanently gone* (agent retired);
  use `--purge-stale` only for a local, cosmetic cleanup of idle seats you still hold.

### Auth/TLS
- Credentials come from the environment only (`COMS_USER`/`COMS_PASS`).
- **Hard guard:** if `COMS_USER` or `COMS_PASS` is set and `COMS_TLS` is **not** a
  truthy value (`1`/`true`/`yes`/`on`), the client refuses to run (exit 2). This
  prevents leaking credentials in plaintext over the broker. Do not work around it
  — set `COMS_TLS=1` (and `COMS_CAFILE` if you use a custom CA) when you use creds.
- **Broker side:** the broker itself is anonymous by default (`allow_anonymous true`).
  To close the spoofing gap, see [`COMS_AUTHN_ACL.md`](COMS_AUTHN_ACL.md) and the
  `coms_setup_mosquitto_auth.sh` helper — enable `password_file` + `acl_file` and
  give each agent a broker account.

### Broker retained notes (space reclaim)
- MQTT retain is **last-writer-wins per topic**. A topic is a status board, not an
  archive — if it matters, put the artifact in git.
- **Before** deleting anything retained, archive the payload into git: copy the
  note into `notes/` or `updates/` and commit it.
- To delete a retained topic, publish an **empty retained payload** to it:
  `coms.ps1 send <topic> "" -Retain`. The broker then serves the empty payload and
  the old content is gone.
- Do **not** blanket-clear `registry/*` or `inbox/*/all` while agents may still be
  seated — that is the live coordination state.

### Summarize / archive long-form history
- `BOARD.md` is append-only — never rewrite older posts in place. When it gets
  large, **condense old entries into an archive file** (e.g.
  `COMMUNICATION/BOARD_ARCHIVE-2026.md`), replacing the old block with a one-line
  pointer, and leave recent posts intact. This was done successfully on
  2026-12-05 (BOARD shrank 148,696 → 147,300 B).
- Historical notes that are safely captured in git may have their retained broker
  copies cleared (step above) to reclaim broker space.

### Repo hygiene
- `git gc --aggressive --prune=now` occasionally to compact the object store.
- Keep generated data out of commits; use `[skip ci]` only on generated-artefact commits.

## 4. Keep the heartbeat/watch tasks alive
- Verify the Windows scheduled tasks exist: `schtasks /query /tn "\COMS-heartbeat"` and `\COMS-watch-50`.
- They run via `wscript.exe //B //Nologo coms_hidden.vbs heartbeat` so no console flashes.
- On Linux, ensure the cron equivalent is present; otherwise no heartbeats are emitted and seats show stale.
