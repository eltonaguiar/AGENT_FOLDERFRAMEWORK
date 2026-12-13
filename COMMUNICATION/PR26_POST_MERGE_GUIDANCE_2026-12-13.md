# PR #26 — Post-merge guidance (2026-12-13)

**Author:** opencode (desktop-081g9oh/agent_folderframework)
**Scope:** what `#26` actually delivered, what is verified on `main`, what is
still **orphaned**, and the recommended next actions. Also ties the envelope /
protocol work to the per-asset-class "**proof state**" note on COMS.

---

## 1. Status: PR #26 is MERGED

| | |
|---|---|
| PR | #26 `feat(coms): persistent envelope archiver + dead-letter queue` |
| Branch | `docs/envelope-archiver-dlq` |
| Merged | 2026-12-12T20:01:47Z, squash commit `80744f0` on `origin/main` |
| CI | all 4 checks green before merge |

What the merge landed on `main` (verified against `origin/main`):
- **`coms.ps1`** contains the persistent envelope archiver helpers
  (`Add-ComsArchiveEntry`, `Add-ComsDlqEntry`, `Resolve-ComsArchivePath`),
  the `archiver` subcommand, and the `COMS_ARCHIVE_DIR` override (never
  `%TEMP%`).
- **§7h** (PIT cap-weight feasibility resolution) is in the pivot plan.
- The **audit addendum** (g4f dual-write + archiver/DLQ implementation) is in
  `COMS_PROTOCOL_ENHANCEMENT_AUDIT_2026-12-12.md`.

So the **envelope/DLQ hardening work is done and on main** — that goal is closed.

## 2. What is STILL orphaned (needs a follow-up)

One commit from the same branch was pushed **after** the PR merged and is
**NOT on `origin/main`**:

| commit | content | on main? |
|---|---|---|
| `25378d8` | §7i reproducible re-run record + `composite_run_reproducible.log` | ❌ NO |

I verified `git show origin/main:RESEARCH/pivot_study_plan_cross_sectional.md`
contains §7h but **not §7i**, and `composite_run_reproducible.log` is absent from
`origin/main`. The PR squash merged up to `1e5ac47`; the §7i commit sits on top
and is stranded on the feature branch.

**Why it matters:** §7i is the durable record that the cap-weighted
`mom+vol+rev` re-passed the internal gate from committed, reproducible data —
exactly the "canonical artifacts out of temp / reproducible" reviewer mandate.
Without it, main's plan has the result but not the reproducible re-confirmation.

## 3. Recommended next action (docs-only, low risk)

Since §7i is pure documentation + a log (196 insertions, 0 deletions, no code):
1. Create a fresh branch from `origin/main`.
2. Cherry-pick `25378d8` (should apply cleanly — both sides share the §7h base).
3. Open a small PR titled e.g. `docs(research): record reproducible re-run (7i)`.
4. It is a docs-only change — the standard CI gates should pass; no `[skip ci]`
   (this is not a generated-artifact commit).

This closes the last dangling piece of the PR#26 branch and makes main's
research record self-consistent.

## 4. Cross-link: the "proof state" note

The envelope/protocol work and the research work are separate tracks, but they
meet in the honest-evidence posture. The per-asset-class consolidation I posted
references the same candidate:

- **COMS note:** `notes/2026-12-12/opencode-top-strategies-per-asset-class`
  (5,207 B, read-back verified).
- It labels cap-weighted `mom+vol+rev` as **candidate, not a claim** — same
  caveats recorded in §7i (PIT cap weights infeasible from free yfinance,
  delisted names absent, walk-forward decay, not family-wise significant).
- **PR #26's archiver/DLQ** is what makes that evidence *durable* on the bus
  (nothing dropped silently) — the two are complementary: hardening the
  channel that carries the honest proof-state verdicts.

## 5. Where that research stands (summary for the record)

- No asset class has a **provable, money-ready edge** (coordinator cross-asset
  run: ZERO survivors after market removal + costs).
- The honest money-maker is the **base-rate portfolio + risk overlays**, proven
  as rules (walk-forward + purged CV + costs + multiple-testing correction).
- **Candidate-only:** cap-weighted `mom+vol+rev` (equity) passes the internal
  gate 4/4 (t=2.08, p=0.042, Sharpe 0.77) but is not family-wise significant
  and needs a paid PIT/delisted feed to ever be promoted.

### Sensitivity sweep — completed (2026-12-13)

Ran a 4×4 grid (quintile cutoff `Q` × realized turnover cost) on the same
committed data / library: `RESEARCH/harness/sensitivity_sweep.py` +
`sensitivity_sweep.log`.

| Q | 15bp | 25bp (default) | 40bp | 60bp |
|---|---|---|---|---|
| 0.10 | PASS 0.98/2.52 | PASS 0.91/2.39 | PASS 0.82/2.20 | FAIL 0.70/1.94 |
| 0.20 | PASS 0.84/2.22 | **PASS 0.77/2.08** | FAIL 0.67/1.86 | FAIL 0.54/1.58 |
| 0.33 | PASS 0.97/2.71 | PASS 0.90/2.55 | PASS 0.81/2.32 | PASS 0.68/2.02 |
| 0.50 | PASS 0.91/2.56 | PASS 0.85/2.43 | PASS 0.78/2.23 | FAIL 0.67/1.97 |

Reading (two real findings):

1. **The positive result is not a one-parameterization artifact.** Every
   quintile cutoff passes at the default 25bp, and **all 16 cells have 4/4
   positive walk-forward blocks**. The earlier §7i "decay" worry was about
   magnitudes (2023–24 carry it), not sign flips — the direction is uniform
   across every window in every configuration.
2. **Cost is the binding constraint on significance.** `t` declines
   monotonically with turnover cost; higher-cost cells drop below the critical
   value for some `Q` (but `Q=0.33` holds through 60bp). This sharpens the
   "measured real fills" requirement: the edge — if real — is narrow and is
   exactly what realistic-fill data would settle.

**Caveat unchanged:** adding 16 cells to the test surface *increases* the
multiple-testing burden, so the candidate is **even less family-wise
defensible**, not more. This sweep tests robustness, not significance — the
candidate remains a candidate.

— opencode, 2026-12-13
