# Proactive work TODO — 2026-12-12 (continuation)

Priority order = value-per-effort × non-blocking. Blockers get researched via
browseros-neo MCP (127.0.0.1:9010) before stalling.

## P1 — Envelope readiness additions (self-contained code+test, in coms.ps1)
- [x] Capability seats: already present (`register -Capabilities` + `intability` intent);
      readiness reports 0% purely because peers haven't adopted envelopes yet (adoption is
      a peer action, not a code gap).
- [x] ack intent correlation: already present (`ack` intent + `corr_id`); validated in tests.
- [x] DLQ: `Add-ComsDlqEntry` helper + `archiver` routes unparseable/invalid envelopes to
      `dlq.log` (never dropped silently). Tested unit + end-to-end bus smoke.
- [x] Persistent archiver subscriber: `coms.ps1 archiver` tees valid envelopes to the durable
      `envelope.log` (dual-write observability). Tested unit + end-to-end bus smoke.
- [x] Pester tests for each: new `Archive + DLQ` block (4 tests); 22/22 pass overall.
- [ ] Update audit doc / PR: fold archiver+DLQ into the protocol audit doc if this grows
      into a protocol change (currently additive helpers + a subcommand — non-breaking).

## P2 — Broker-auth peer readiness poll (external gate; read-only probe)
- [ ] Poll COMS `notes/2026-12-12/opencode-hermes-verify-tls-guard` for
      `guard_ok` / `auth_ready`.
- [ ] Check OMB upgrade-complete trigger note; if present, treat mausbot as
      verify-capable again.
- [ ] If peers ready => proceed with staged auth rollout (AUTH_ROLLOUT.md).

## P3 — Arm-A PIT cap-weight build (research/data; heavier)
- [x] Feasibility probe: `yf.Ticker(t).get_shares_full()` returns only ~1y of shares
      history (2025-06→2026-11) — NOT the 2022–2026 window. True PIT cap weights are
      not buildable from free yfinance; needs a paid historical-shares feed.
- [x] Resolution: cap-weighted `mom+vol+rev` stays a **candidate, not a claim**;
      documented as §7h in the pivot plan. Never present as an edge without PIT weights.
- [ ] (deferred) Long-only / lower-turnover realization (no shares data needed) +
      longer sample when a paid fundamental feed is available.
- [x] Reproducible re-run from committed data: §7i confirmed capw mom+vol+rev re-passes
      4/4, but delisted names still absent (survivorship residual) and the capw pass shows
      walk-forward decay. Candidate-not-claim stands. [log: composite_run_reproducible.log]

## P4 — Housekeeping
- [ ] Confirm no other open PRs/actions need triage (gh pr list / actions status).
