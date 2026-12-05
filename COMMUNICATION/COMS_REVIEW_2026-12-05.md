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

`COMMUNICATION/test_coms_linux.sh` — **39/39 PASS, 0 fail, 0 skip** against a
local mosquitto. Section 9 adds `check sees the multi-retained child` and
`listen wakes on a multi-retained broadcast`; section 10 adds one regression per
hardening fix: R2 (newest row wins even when listed first), R3 (warning outside
a worktree), R4 (short value accepted / long credential refused), R7 (a row that
merely mentions the inbox survives unregister), R8 (unknown flag rejected), R9
(`--wait 0` clamped), R10 (`note` payload + exact byte count). The prior checks
(B1, B3, B4, B5, 500 KB `--file`, roster upsert, dedupe, secret guard) still
pass. Windows client: cold-read only; `pwsh` is not installed on gx10, so the
`coms.ps1` edits are unexecuted here.

## Fixed in the follow-up commit (R2–R10)

| ID | Severity | Fix |
|---|---|---|
| R2 | HIGH | `roster` collects every candidate per seat, sorts by `registered_at`, then merges oldest→newest. Arrival order no longer decides who wins, so a stale retained payload cannot overwrite a fresher local `goal`/`todo`/`commits`. Windows `roster` was rewritten to merge the same way (it previously dumped local rows and broker rows side by side). |
| R3 | MED | `register` warns when the seat name came from a folder because there is no git toplevel and no `COMS_HOST`/`COMS_WORKTREE` — the invented `inbox/<host>/tmp/...` reads as registered but nobody can reach it. |
| R4 | MED | `assigned-secret` now needs a 20+ char credential-shaped run, so `token: 12345678` passes while a real key is still refused. Documented in the code that this is a speed bump, not a guard: direct `mosquitto_pub` bypasses it and the broker is anonymous/plaintext. |
| R5 | MED | `timeout` resolved once into `TIMEOUT_BIN` (`timeout` → `gtimeout` → none) behind a `tmo` wrapper; all 9 call sites converted. macOS no longer breaks `status`/`check`/`topics`/`roster`/`read`. |
| R6 | LOW | Duplicate-seat probe uses `mosquitto_sub -C 1` instead of `\| head -n1`, so a SIGPIPE no longer hides a genuine duplicate. |
| R7 | LOW | `unregister` parses each row and compares the `inbox` field, instead of deleting any line containing the inbox as a substring. Also fails loudly when the registry tombstone cannot be published. |
| R8 | LOW | `send` rejects a flag-shaped token in the topic position; a leading dash after the topic is still ordinary message text. Same guard on Windows. |
| R9 | LOW | `check` (and `note`) clamp `--wait 0` to 1s instead of passing `-W 0`, whose meaning varies by mosquitto build. Same clamp on the Windows `check`/`topics`/`note` paths. |
| R10 | LOW | New verb `COMS note <topic>`: reads exactly one message (`-C 1`, 20s ceiling), prints the UTF-8 payload and its byte count (`-N -F '%p'` so the count is the payload, not payload+newline). `check`'s notes hint now points at it instead of raw `mosquitto_sub`. |

## Residual limits (by design, not bugs)

- The broker is anonymous and plaintext. Nothing secret belongs on the bus; the
  content filter only stops accidents from the two clients.
- Broadcast slots stay unguarded — they are shared. Use `send --multi` and read
  with `check`/`read`, which now see the children.
- Two agents editing one file is Git's problem, not COMS'. The bus carries
  wake-ups only.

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
