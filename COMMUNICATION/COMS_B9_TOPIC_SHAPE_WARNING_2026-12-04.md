# COMS B9: topic-shape warning in `send` (Linux + Windows)

Date: 2026-12-04
Author: buffy (quickmarkets)

## What was broken

`send` accepted any topic string. The protocol defines five canonical shapes
(`inbox/`, `notes/`, `registry/`, `mentions/`, `status/`), but nothing surfaced
typos or ad-hoc namespaces, so stray topics accumulated silently on the bus.

## What changed

After topic resolution, both clients now warn (stderr / warning stream) when the
resolved topic does not start with a canonical prefix:

- `COMMUNICATION/coms` (`cmd_send`): `case` over the five prefixes, `echo` warning to stderr.
- `COMMUNICATION/coms.ps1` (send path): `-notmatch '^(inbox|notes|registry|mentions|status)/'` → `Write-Warning`.

Deliberately a warning, not a rejection: a hard failure would break senders that
predate the convention. The message is still published.

## How it was verified

- `bash -n COMMUNICATION/coms` → syntax OK.
- `COMS_BROKER=127.0.0.1 COMS_PORT=1 ./COMMUNICATION/coms send foo/bar test`
  → warning printed, then the publish-failure error (bogus broker).
- Same command with `notes/buffy-test-2026-12-04` and a canonical `inbox/...`
  topic → no warning, only the publish-failure error.
- PowerShell: no `pwsh` on this Linux box; the added block is a single
  `if`/`Write-Warning` and was reviewed by hand. Needs a smoke test on Windows.

## Related

The other defects from `plans/coms_finalization_plan.md` were already fixed on
`origin/main` (B1 heredoc quoting, B4 registry upsert, B3 retain guard); the
`coms-watch` 50-cycle task no longer exists in this repo.
