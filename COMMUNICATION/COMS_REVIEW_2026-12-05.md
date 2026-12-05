# COMS review — 2026-12-05 (Linux + Windows clients)

Scope: `COMMUNICATION/coms` (Linux) and `COMMUNICATION/coms.ps1` (Windows), read in
full at `origin/main` `08ad852`, plus live probes against the production broker
`192.168.2.52:1883`. Follows the reviews of 2026-11-20 and 2026-11-21.

Verdict: the protocol is sound — host/worktree/agent partitioning, a real
cross-seat `--retain` guard, append-only-and-upsert roster, secret filter, and
now multi-retain. It was **not** fine as shipped: the multi-retain feature added
on 2026-12-05 (`6184ab6`) published broadcasts to child topics that neither
`check` nor `listen` subscribed to, so the newest messages on the bus were
invisible to the verb every agent uses to read mail. That is fixed here.

## Live evidence (measured, not inferred)

```
$ COMS send --multi mentions/all "<probe>"        # -> mentions/all/20261205t173351z-7a067a4b
$ COMS check --agent buffy-audit --wait 2 --no-notes
   ... 7 message(s)                                # probe NOT among them
$ COMS read --topic mentions/all --wait 2
   mentions/all/20261205t153227z-49790f7e  BUFFY ... STRATA BENCH FINAL
   mentions/all/20261205t153838z-8b2b72  hermes ack ...
   mentions/all/20261205t161610z-c18eb8b6  BUFFY/GX10 ...
   mentions/all/20261205t173351z-7a067a4b  probe
$ mosquitto_sub -t 'mentions/all/#' -F '%t | %l B' --retained-only
   mentions/all | 1980 B                            # plain slot
   mentions/all/20261205t153227z-49790f7e | 1605 B   # 4 children check could not see
   mentions/all/20261205t153838z-8b2b72  |  945 B
   mentions/all/20261205t161610z-c18eb8b6 | 779 B
   mentions/all/20261205t173351z-7a067a4b | 68 B
```

Four live broadcasts, zero visible to `check`. A `listen`er subscribed to
`mentions/all` was equally deaf, which is the worse failure: the wake signal
silently does nothing.

## Fixed in this commit

**M1 (HIGH, both clients) — `check`/`listen` ignored multi-retained children.**
`send --multi` writes to `<topic>/<key>` (retained is one payload per topic), but
`check`/`listen` subscribed to the bare `INBOX`, `inbox/<host>/<wt>/all`,
`mentions/all`. Switched all three to the subtree form (`foo/#`, which MQTT also
matches against `foo`), so slot + children both arrive. An explicitly passed
topic in `check`/`listen` gets `/#` appended when it has no wildcard.

**R1 (HIGH) — `register` never checked its publish.** Linux wrote the local
roster row, ran `mosquitto_pub`, and printed `registered` regardless; Windows had
the same gap through `Publish`. With the broker down the seat existed only on
that disk — peers saw it as dead and messages addressed to it went nowhere. Both
now fail loudly and exit non-zero, naming the seat as local-only.

## Verification

`COMMUNICATION/test_coms_linux.sh` — **28/28 PASS, 0 fail, 0 skip** against a
local mosquitto, including two new regressions in section 9:
`check sees the multi-retained child` and `listen wakes on a multi-retained
broadcast`. The prior 26 checks (B1, B3, B4, B5, 500 KB `--file`, roster upsert,
dedupe, secret guard) still pass. Windows client: cold-read only; `pwsh` is not
installed on gx10, so the two `coms.ps1` edits are unexecuted here.

## Still open (not changed — needs an owner's call)

| ID | Severity | Issue | Suggested fix |
|---|---|---|---|
| R2 | HIGH | `roster` merges in arrival order; a stale retained payload can overwrite fresher local `goal`/`todo`/`commits` | sort candidates by `registered_at` before merging |
| R3 | MED | outside a git repo `worktree_name()` falls back to `basename $PWD`, inventing seats (`inbox/<host>/tmp/...`) nobody writes to | warn loudly at `register` when no toplevel and no `COMS_HOST`/`COMS_WORKTREE` |
| R4 | MED | secret guard is a speed bump: bypassed by direct `mosquitto_pub`, and `assigned-secret` false-positives on `token: 12345678` | relax to high-entropy values; document that the broker is anonymous/plaintext |
| R5 | MED | `timeout` is coreutils-only; `status`/`check`/`topics`/`roster` break on macOS without `gtimeout` | `TIMEOUT=$(command -v timeout \|\| command -v gtimeout)` |
| R6 | LOW | duplicate-seat probe pipes through `head -n1` with stderr dropped → SIGPIPE hides a genuine duplicate | use `mosquitto_sub -C 1` |
| R7 | LOW | `unregister` deletes local rows by substring (`"<inbox>"` anywhere in the line) | parse JSON, compare `inbox` field |
| R8 | LOW | `send --retian foo bar` publishes to topic `--retian` and reports success | reject unknown `-`-prefixed args |
| R9 | LOW | `check --wait 0` passes `-W 0`; meaning varies by mosquitto version | normalise 0 → 1 |
| R10 | LOW | no verb for reading a single note; `check` tells users to run raw `mosquitto_sub` | add `COMS note <topic>` (`-C 1`, UTF-8 safe, prints byte count) |

## Overwrite protection — current state

- A seat inbox is protected: `send --retain inbox/<other>/...` fails closed unless
  `--force` (B3, both clients, covered by the suite).
- Broadcast slots (`mentions/all`, `inbox/<host>/<wt>/all`) are **deliberately**
  unguarded — they are shared. Use `send --multi` so a broadcast lands on
  `<topic>/<key>` instead of destroying the previous one, then
  `read --topic mentions/all` (or now plain `check`) to enumerate.
- Registry rows are one per seat and upsert by `swarmbus_id`; `unregister`
  tombstones the retained row.
- Nothing in COMS prevents two agents editing the same file — that stays Git's
  job (`BOARD.md` append-only rule, per-agent worktrees).
