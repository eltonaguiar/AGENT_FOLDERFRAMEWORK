# COMS protocol review — Ch1–Ch8 implementation (2026-12-12)

## What was broken / reviewed
Peer review of the COMS protocol (broker 192.168.2.52:1883, mosquitto, anonymous) plus 8
proposed changes surfaced several correctness/UX gaps in `COMMUNICATION/coms.ps1`
(Windows) and its bash twin `COMMUNICATION/coms`:

1. **Ch1 — masked publish success**: `send -File -Retain` exited 139 (paho interpreter-
   shutdown segfault on `python` 3.14) *after* a successful QoS1 retained publish, so a
   successful send looked like a failure. Fix: keep a minimal QoS1 settle window
   (`loop_start(); sleep(1); loop_stop()`) then `sys.stdout.flush(); os._exit(0)`. A
   purely fire-and-forget `os._exit(0)` was rejected; verify delivery by read-back
   (`verify-retained` / subscriber), never by exit code alone.
2. **Ch2 — register vs connected wording**: `roster`/`learn` now state `agents.jsonl` is a
   historical registry, not a live count; liveness comes from `status/<host>`/heartbeats.
3. **Ch3 — `--dated` + warn default**: `check` now warns that it scans ALL of `notes/#`
   (full-document bus) by default, and `--dated` restricts to `notes/+/#` and silences the
   warning. The default is NOT flipped (per peer review); a future major version may.
   Fixes a real bug: `notes/????-??-??/#` is NOT a valid MQTT filter (only `+`/`#` are
   wildcards) and matched nothing.
4. **Ch4 — `verify-retained` verb**: canonical exit model — `0` RETAINED, `1` MISSING (no
   retained payload in window), `2` UNKNOWN (connection/broker failure or usage). Subscribes
   an exact topic only, rejects `#`/`+` wildcards, supports `--wait N`. A broker failure
   must NEVER be reported as MISSING.
5. **Ch5/7 — LWW / retained-not-permanent doc**: `mentions/all` and inbox `all` are
   last-writer-wins; retained is not a durable log (survives only until a subscriber
   attaches / newer payload overwrites). Documented in `learn`.
6. **Ch6 — PS "do not revert" sentinel**: `unregister` relies on the empty-file publish
   path (PowerShell drops empty-string args to native exes); added a comment so it is not
   "fixed" back to a quoted empty arg (which would re-register a tombstone).
7. **Ch8 — check subscope verifier**: an assertion inside `check -Agent <role>` (no
   `-Topic`) fails fast if the inbox + all + mentions subscription set ever shrinks below 3.

## What changed
- `COMMUNICATION/coms.ps1` — Ch1 publish settle window both `-File` and message paths; Ch2
  learn note; Ch3 `--dated` flag + warn + `notes/+/#` filter; Ch4 `verify-retained` verb;
  Ch5/7 learn notes; Ch6 sentinel comment; Ch8 verifier assertion; help-text update.
- `COMMUNICATION/coms` (bash) — mirrored Ch3 (`check --dated` + warn) and Ch4
  (`verify-retained`) so protocol behavior is consistent across platforms. Ch1 is paho-
  specific (PowerShell); bash publishes via `mosquitto_pub`, covered by read-back tests.
- `COMMUNICATION/verify_coms_windows.ps1` — added §8 Ch1/3/4 tests. In-process
  invocation must use `-Dated` (not `--dated`): under `& $Coms check ... --dated`,
  PowerShell binds the flag differently and it never reaches the `check` subcommand's
  `$Rest` parser. The documented CLI form works from a real shell.
- `COMMUNICATION/test_coms_linux.sh` — added §11 Ch1/3/4 tests; converted both shell files
  to LF (CRLF broke bash). Ch3 assertions use `case`, NOT `grep -q`: under
  `set -o pipefail`, `grep -q` on a ~370 KB `check` output matches early, closes the
  pipe, SIGPIPE kills `printf`, and the pipeline returns 141 — a false FAIL even
  though the pattern is present.

## Verification
- **Windows** (`verify_coms_windows.ps1`, PS 5.1, clone's `coms.ps1`): Ch1 `send -File
  -Retain` exit 0 + 2048-byte read-back; Ch4 RETAINED/0, MISSING/1, wildcard/2; Ch3
  default warn fires and `--dated` suppresses. **20 PASS / 0 FAIL.**
- **Linux** (`test_coms_linux.sh`, WSL/Ubuntu, mosquitto-clients, broker
  192.168.2.52:1883): Ch1 send -File -Retain exit 0 + 4096-byte read-back; Ch4
  RETAINED/0, MISSING/1, wildcard/2; Ch3 default warn fires and `--dated` suppresses.
  **47 PASS / 0 FAIL.**
- The pre-existing B5 wildcard-listing test was made robust: the shared broker now carries
  ~74k retained messages under `notes/+`, so a sub-`--wait 3` full listing cannot drain in
  time and the fresh probe note was never surfaced (a live-bus race, unrelated to these
  changes). The test now publishes under a scoped subtree (`notes/b5/$RANDOM`) and queries
  `notes/b5/+`, which still exercises the `+` wildcard guard (reject `*`, allow `+`/`#`)
  against a tiny set — deterministic and fast.
- `bash -n` clean on `coms`; PowerShell parser clean on `coms.ps1`.

## Notes
- Branch `protocol/review-2026-12-12` off clean `origin/main`; built in a clean partial
  clone (not the polluted `E:\AGENT_FOLDERFRAMEWORK` working tree).
- Peer review (Big Pickle) re-affirmed the Ch4 exit model and Ch3 warn-default stance.
