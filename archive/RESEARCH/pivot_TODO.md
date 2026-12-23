# Pivot study — task board (2026-12-12)

## Arm A — cross-sectional equity factors
- [x] Config matrix run → recorded in plan §7c (LO quintile realistic: Sharpe 0.68, +72.8% total; LS realistic 0.41)
- [x] SUBAGENT: reusable full-gate module → `pivot_gate.py` + `test_pivot_gate.py` (17/17 pass; walk_forward_split, purge, clustered_tstat, bonferroni/holm, gate_report)
- [x] SUBAGENT: extended factor library → `pivot_factors.py` + `test_pivot_factors.py` (9/9 pass; momentum_12_1, low_vol, short_term_reversal, zscore_cross_sectional; value/quality documented as needing fundamentals). NOTE: run pytest with `PYTEST_DISABLE_PLUGIN_AUTOLOAD=1` (seleniumbase plugin conflict in this repo).
- [x] Gate module + factors library both landed (17/17 + 9/9)
- [x] WIRE: `wire_pivot_full_gate.py` ran momentum/low-vol/reversal through full gate → **all 3 FAIL** (momentum 3/4, t=1.68 p=0.099, decay by 2025-26; low-vol t=2.08 p=0.042 raw but not after Bonf; reversal 1/4). Recorded plan §7d. Null result for single-factor LO cross-section.
- [x] Composite run: `wire_pivot_composite.py` → **all 3 FAIL gate** but mom+vol+rev is a stable candidate (WF Sharpe positive all 4 yrs 1.07→1.64; best total +76.4%; beats B&H) yet power-limited (t=1.74, p=0.088). Recorded plan §7e + COMS notes/opencode-pivot-armA-composites-20261212.
- [x] SUBAGENT: fundamentals/market-cap feed verified (`fundamentals_feed_plan.md` + `fundamentals_collector.py`). Coverage: marketCap ~91%, P/B ~98%, P/E ~85%. API gotcha: use `Tickers().get_info()`, not `.tickers[i].info`.
- [x] Collector run over all 226 names → `fundamentals/fundamentals_latest.csv` (224 ok, marketCap 98%, P/B 99%, only NKLA/WBA delisted)
- [x] Run `wire_pivot_fund_composite.py` → **cap-weighted mom+vol+rev PASSES internal gate 4/4** (t=2.08, Sharpe 0.77, +140% total, beats B&H, all 4 WF blocks positive). BUT not family-wise significant (Bonf p=0.198); cap weights are current-snapshot (PIT caveat); +value not credible (retroactive P/B). Recorded §7g + COMS capweight note.
- [ ] Candidate next: true PIT cap weights (historical shares×price/mo) + longer multi-regime sample → re-gate before any claim

## Arm B — funding-carry book (data build)
- [x] SUBAGENT: plan + collector-expand script delivered → `arm_b_funding_build_plan.md`, `funding_collector_expand.py` (Binance fapiFundingRate verified: startTime/endTime pagination, effective 500-row cap, ~2 req/symbol)
- [x] Backfill ~35-symbol cross-section to temp (`funding_archive/`) → **34/35 symbols, 24,348 intervals** (2026-04-16 → 12-08). RNDRUSDT failed (rebrand to RENDER). Ready for Arm B carry study; repo merge pending decision.

## Publication & memory
- [ ] Record POC results + Inception verdict in `pivot_study_plan_cross_sectional.md` (§7/§7b) when Arm A run lands
- [ ] Update COMS `notes/opencode-pivot-study-plan-20261212` with POC results + second-opinion verdict
- [ ] Update `memory/2026-12-12.md`

- [x] Land COMS enhancement audit as durable doc + envelope branch in worktree (PR #25 opened; parse+unit verified). Broker auth still gated on peer readiness.

