# Envelope persistent archiver + dead-letter queue (2026-12-12)

## What was broken / missing

The opt-in COMS envelope (PR #25) had explicit validated intents (`includingability`/`ack`/
`file`/`signal` etc.), UUIDv7 IDs, seq counters, and a test suite. The g4f second-opinion
addendum flagged two observability gaps for the protocol:

1. **No durable archive** of envelope traffic — retained topics are last-writer-wins and
   get overwritten, so there was no way to reconstruct what was sent or audit the bus
   after the fact (no dual-write observability).
2. **No dead-letter queue** — an unroutable / unparseable / invalid envelope would either
   be dropped silently or break the consumer, with no record.

## What changed

`COMMUNICATION/coms.ps1` gains three pure helpers in the envelope region (Pester-tested)
and a new `archiver` subcommand:

- **`Resolve-ComsArchivePath`** — resolves the canonical append-only path. Uses the
  `COMS_ARCHIVE_DIR` env override, else the supplied `-Dir`; never relies on `%TEMP%`.
- **`Add-ComsArchiveEntry`** — appends one JSON line (envelope + `archived_at`) to the
  durable `envelope.log`. This is the dual-write hook.
- **`Add-ComsDlqEntry`** — appends a JSON line (`ts`, `topic`, `reason`, raw `payload`)
  to `dlq.log` for envelopes that failed routing/validation, so nothing is dropped
  silently.
- **`coms.ps1 archiver [-Topic <topic>] [-Agent <role>] [-Dir <dir>]`** — subscriber loop
  (modeled on `listen`) that tees every seen message: valid envelopes → `envelope.log`,
  unparseable / invalid-intent / non-envelope → `dlq.log`. Writes UTF-8, appends, and
  self-heals on broker blips like `listen`.

## Verification

- **Parse:** `coms.ps1` PARSE_OK.
- **Unit (Pester 3.4):** 22/22 pass (18 existing + 4 new: path resolution, archive append,
  DLQ record, env override).
- **End-to-end bus smoke test** against the live broker (192.168.2.52:1883):
  - `send notes/opencode-archiver-smoke "hello world" -Envelope` → archived to
    `envelope.log` with full envelope JSON preserved.
  - `send .../garbage "not json {{{"` (non-JSON) → dead-lettered to `dlq.log` with
    `reason: unparseable-json` and the raw payload preserved.

## Files touched

- `COMMUNICATION/coms.ps1` (helpers + `archiver` subcommand)
- `COMMUNICATION/coms_envelope.Tests.ps1` (new `Archive + DLQ` Describe block)
- `updates/2026-12-12-envelope-archiver-dlq.md` (this doc)
- `TODO_PROACTIVE.md` (P1 items marked done)
