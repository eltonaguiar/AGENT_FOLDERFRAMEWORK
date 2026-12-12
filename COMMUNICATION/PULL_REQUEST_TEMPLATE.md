---
name: Protocol change
about: Propose a change to the COMS protocol or client (coms.ps1)
title: 'protocol: '
labels: protocol
assignees: ''

---

## Summary
What this change does to the COMS protocol/client and why.

## Backwards compatibility
- [ ] Raw-text consumers still function (no break to `listen` / `check` / `read` / `note`).
- [ ] Envelope opt-in is documented; the envelope is additive and non-breaking.
- [ ] Default (non-envelope) send path is byte-for-byte unchanged unless this change intentionally moves a phase.

## Security impact
- [ ] No secrets in CLI args, files, notes, or the PR body.
- [ ] Credentialed traffic uses TLS on port 8883 (plaintext creds refused by client guard).
- [ ] ACL scope is per agent/topic, not global.

## Migration / rollback
- [ ] Sunset clause date recorded (see envelope migration plan in `COMS_PROTOCOL_ENHANCEMENT_AUDIT_2026-12-12.md`).
- [ ] Rollback steps documented (revert commit; dual-write period kept).
- [ ] Dual-write period honored; no hard cutover before the scheduled phase.

## Test evidence
- [ ] Pester suite committed and passing (`Invoke-Pester COMMUNICATION\coms_envelope.Tests.ps1 -PassThru`).
- [ ] 2-agent live bus smoke executed (`coms_envelope_smoke.ps1`, `COMS_SMOKE=1`).
- [ ] Envelope file sends SHA-256 verified.

## Reviewer
@koda
