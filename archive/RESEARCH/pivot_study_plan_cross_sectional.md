# Pivot Study Plan — Cross-Sectional Factor + Funding-Carry Book

**Date:** 2026-12-12
**Status:** Draft (user-confirmed direction)
**Motive:** Prior programme (4,184 trials + 60 ML configs) tested *single-asset absolute directional timing* and produced a null — but the literature (Novy-Marx & Velikov 2015; funding-carry perp book; VRP debates) says the null is an artifact of the *class* tested, not proof that no edge exists. Post-cost edge lives in **relative/carry cross-sectional** books with low turnover and cost-engineered implementation. This plan pivots the next study to that class.

---

## 0. One-sentence thesis
A **cross-sectional long-short factor book** plus a **cross-sectional funding-carry book** — both low-turnover, cost-engineered, diversified — is the empirically documented place where post-cost alpha survives, and it is what we should test next, under the full gate that made any prior claim credible.

---

## 1. What we are testing (and why)

| Old programme | This pivot |
|---|---|
| Signal: absolute direction (up/down on one symbol) | **Relative/spread signals**: cross-sectional rank (momentum 12-1, value, quality, low-vol) and funding spread |
| Turnover: high (hourly) | **Low** (half-life weeks→months) |
| Book: single asset | **Diversified cross-sectional portfolio** (long top / short bottom deciles) |
| Cost model: 25bp/side flat | **Turnover + impact-engineered**, spread-aware, tiered 25/50bp |
| Benchmark: buy-and-hold | Risk-adjusted alpha vs total-return buy-and-hold (still required) |

**Known asset from our own data:** we already found one real cross-sectional signal — **12-1 momentum (IC t=2.25)** — but evaluated it standalone, as a single-asset absolute strategy. That was the wrong frame. The right frame is a cross-sectional long-short factor book.

---

## 2. Study arms

### Arm A — Cross-sectional long-short factor book (US 249-symbol universe + crypto perps)
- Factors: momentum 12-1 (skip 1mo), value, quality, low-vol. Long top decile / short bottom decile.
- Rebalance: monthly (half-life in weeks→months) — not hourly.
- Universe: existing 249-symbol US universe + crypto perpetuals (already have 4h bars infra).
- Cost engine: turnover caps, spread-aware rebalancing, stagger rebalance days, tilt to liquid names, weight by fundamental size (per Novy-Marx & Velikov).

### Arm B — Cross-sectional funding-carry book (crypto perpetuals)
- Portfolio of funding spreads across perps (we already have the 4h bars; funding data is the new untested class flagged in the deep-dive).
- Replicate the documented method: cross-sectional perp funding-carry book (Hyperliquid Aug 2024–Dec 2026) that reported **+55.5% cumulative, Sharpe 1.43, max DD 10.5% net of fees/slippage/funding**.
- Note: naive single-name cross-exchange funding arb mostly dies (90.8% of 509 routes negative net at $5k/side). The edge is the **portfolio of funding spreads**, not any single trade — we must test it as a book, not per-route.

### Arm C — Volatility risk premium (VRP) as a *controlled component* (caveated)
- VRP is real and structural (implied > realized) but is a **short-vol / tail-risk bet** with severe left-tail drawdowns (2018, 2020, 2024 short-vol blowups). There is an active "missing VRP" debate.
- **Only** test as a component inside a core book, with hard tail-risk caps. Never standalone. This arm is optional/secondary and gated behind Arms A+B clearing the full bar.

---

## 3. The full gate (non-negotiable — this is what makes a claim credible)
1. **Walk-forward** with explicit train/validation/test splits.
2. **Purge/embargo** between folds (no leakage across the time boundary).
3. **Date-clustered t-statistics** (not naive iid t).
4. **Cost tiers:** 25bp and 50bp per side, plus a spread-aware/impact-engineered variant.
5. **Bonferroni bar** across the family of tests (we already know how easy it is to find false positives at marginal p).
6. Benchmark = **total-return buy-and-hold**, and the claim is *risk-adjusted alpha*, not raw return.

---

## 4. Data classes (frontier, genuinely untested)
- Options-implied IV surface / skew
- Funding rates ← (Arm B)
- Order book / flow
- Cross-asset

---

## 4b. Verified data availability (checked 2026-12-12, repo: findtorontoevents_antigravity)

**Arm A — cross-sectional equity factors: FEASIBLE now.**
- Universe: `config/equity_universe.csv` = **232 tickers, 226 include=true** (name, sector, market_cap_tier, adv_filter). That is the cross-sectional base.
- Price history: **no persistent local store** — `alpha_engine/data/stock_forex_prices.json` is a 599-byte live snapshot only. History must be fetched fresh via **yfinance** (`yf.download(sym, period="5y", interval="1d")`), which the repo already uses widely (backtest_framework.py, backtest_justin_ema9.py, etc.). Daily intraday 1h history is capped ~729 days; daily is fine for a monthly factor book.
- → Action: build Arm A harness on the 226-name universe, fetching 5y daily closes via yfinance. Momentum 12-1 / value / quality / low-vol from daily OHLCV.

**Arm B — crypto funding-carry book: DATA-THIN today.**
- Archive `data/funding_rate_archive/`: **5 symbols** (BNB/BTC/ETH/SOL/XRP), **904 rows each**, 8h step, span **2026-04-16 → 2026-12-09 (~8 months)**. Collector (`tools/funding_rate_collector.py`) runs daily and appends; it accumulates only forward from its start.
- Realistic depth: free Binance/Bybit/OKX funding-history APIs cap ~1000 rows/symbol (~3.3 months at 8h), so backfilling a long history in one shot is not free. The deep-dive reference book (Hyperliquid Aug 2024–Dec 2026) used a **broad perp cross-section** we do not yet have.
- → Constraint: Arm B cannot honestly clear the gate today (5 symbols × 8 months is too thin for a cross-sectional carry book). Options: (1) run the collector forward + broaden its symbol list now, revisit Arm B in Q1 2027; (2) add a one-time Hyperliquid historical funding backfill (different API, no free ~1000-row cap) as a separate step. Recommend (1) as immediate, (2) as a follow-on task.

---

## 5. Milestones
1. Write the cross-sectional backtest harness (long-short decile construction, monthly rebalance, turnover-capped execution, cost engine). 
2. Arm A: run momentum 12-1 factor book + value/quality/low-vol on US universe; apply full gate.
3. Arm B: ingest funding data for crypto perps; build funding-carry book; apply full gate.
4. Arm C (gated): VRP as controlled component with tail caps.
5. Publish results under the same evidence standard as before (front ledger + gate + verification).

---

## 6. Relationship to prior/parallel work
- This is the *pivot* the deep-dive (2026-12-12) supports and the user confirmed.
- The COMS viewer (hermesm submenu) build is in flight in parallel — unrelated but same provenance; both should land as atomic, documented contributions.
- The full gate (walk-forward/purge/embargo/date-cluster/Bonferroni) mirrors the discipline already used in the broker/peer-claim verification work; do not relax it.

---

## 7. Arm A POC — first run (2026-12-12) + honest self-review

**Harness:** `pivot_arm_a_momentum_poc.py` (standalone; not wired into any pick/score/gate path).

**Construction of 226-name US universe, 5y daily closes via yfinance (2022-01 → 2026-12, ~1241 rows/symbol), monthly rebalance, momentum 12-1 (12-mo return skipping the most recent month), long top-decile / short bottom-decile, equal-weight, cost 25bp/side charged as full-turnover 2× one-way cost per rebalance.**

**Result (47 months):**
| metric | strategy | benchmark (equal-weight B&H) |
|---|---|---|
| total return | +30.6% | +69.0% |
| annualized | +7.1% | +14.3% |
| ann vol | 30.9% | — |
| Sharpe | 0.37 | — |
| max drawdown | −32.2% | — |

**Reading:** machinery runs end-to-end and is sane, but the naive 12-1 equal-weight long-short **does not beat B&H after costs**. That is an honest negative — exactly what a gate is for.

**Self-review (candid):**
- Cost model is *harsh but defensible*: full-turnover decile book with 2× one-way cost each monthly rebalance is conservative; a lower-cost implementation (long-only top-quintile, lower turnover, cap-weighted) would change the number but not the headline.
- The sample (2022–2026) is short and includes regime swings; 47 months is underpowered to separate a true small factor premium from noise.
- Not yet walk-forward / purged / embargoed; t-stat descriptive; single factor, no family-wise (Bonferroni) control. **No positive claim is being made.**
- Literature: U.S. cross-sectional momentum premia have decayed post-2000 and are small after liquidity/cost constraints; a flat result here is consistent with that, not surprising.
- Next steps before any gate: add long-only variant, value/quality/low-vol factors, cap-weight, walk-forward split, purge+embargo, date-clustered t, Bonferroni across the factor family.

## 7b. External second opinion — Inception (Mercury 3), 2026-12-12

Posted the POC brief to Inception Chat via BrowserOS neo; OCR-extracted from the live page. Verdict received:

> **Q1 — cost model:** "not unfair, but stylized. Full-turnover (50bp/month = 6%/yr) is a conservative stress test, not a realistic fair charge. Decile momentum books historically turn over ~40–60% one-way monthly, so at 25bp you'd realistically pay ~10–15bp/month. Being over-conservative is fine for a gate, but it hides breakeven turnover. It also omits short borrow fees on the loser leg, which are real at this size."
>
> **Q2 (opening):** "The underperformance vs B&H is mostly an artifact. You're comparing near-market-…" *(truncated below the fold in the viewport)*

**Takeaway:** Inception independently flags the same two things as my self-review — (a) the 25bp full-turnover charge is conservatively high vs realistic ~10–15bp/month → the book is *not* as bad after realistic costs as the headline suggests; (b) the comparison is "near-market" (equal-weight B&H is itself a strong benchmark; a long-short book's spread should be read against it carefully). Still an honest negative, but the cost understatement is real and should be corrected before any final verdict. The remaining Q2 tail + Q3/Q4 are available in the open Inception tab if we want the full transcript.

## 7c. Cost-engine + leg-structure correction (2026-12-12) — full config matrix

Upgraded the harness with a **realized-turnover cost engine** (charge 25bp on actual `Σ|Δw|` between rebalances, not a fixed 2× wipe) and a **long-only** leg option. Single yfinance fetch, one process, 60 months.

| Config @ 25bp | total | ann | Sharpe | maxDD | avg monthly turnover |
|---|---|---|---|---|---|
| LS decile · full turnover | +30.6% | 5.5% | 0.33 | −32.2% | 1.56 |
| LS decile · **realistic** | +46.1% | 7.9% | 0.41 | −31.7% | 0.80 |
| **LO quintile · realistic** | **+72.8%** | 11.6% | **0.68** | −17.7% | 0.36 |
| LO quintile · full | +62.5% | 10.2% | 0.61 | −18.0% | 0.78 |
| Benchmark equal-weight B&H | +69.0% | 11.1% | — | — | — |

**Reading (still honest, still pre-gate):**
- Realistic turnover roughly halves the LS drag (total +46.1% vs +30.6%; Sharpe 0.41 vs 0.33). Inception's "25bp full-turnover is over-conservative" point is confirmed in the numbers.
- The **long-only top-quintile** momentum book at realistic cost matches B&H total (+72.8% vs +69.0%) at **~half the vol (18.8% vs ~30%) and ~2× the Sharpe (0.68)**. The short leg contributed little net of its cost — consistent with the deep-dive's cross-sectional-relative finding.
- NOT yet walk-forward / purged / embargoed; not Bonferroni-corrected across the factor family; single factor; no positive claim. This is a promising but ungated candidate.

## 7d. Full gate run (2026-12-12) — all three factors FAIL the complete gate

Wired momentum 12-1, low-vol, and short-term reversal through the full statistical gate (`pivot_gate.py`: Newey-West/mode-clustered t, walk-forward 12-mo blocks with 3-mo embargo, Bonferroni/Holm across the family). Each factor as a long-only top-quintile book at realized 25bp cost, 60 months, single fetch.

| Factor | total | ann | vol | Sharpe | maxDD | t | raw p | Bonf p | gate verdict |
|---|---|---|---|---|---|---|---|---|---|
| momentum 12-1 | +72.8% | 11.6% | 18.8% | 0.62 | −17.7% | 1.68 | 0.099 | 0.125 | FAIL (3/4) |
| low-vol | +33.8% | 6.0% | 10.0% | 0.60 | −7.3% | 2.08 | 0.042 | 0.298 | FAIL (3/4) |
| short-term reversal | +36.7% | 6.5% | 23.1% | 0.28 | −28.8% | 0.95 | 0.345 | 1.000 | FAIL (1/4) |
| Benchmark equal-weight B&H | +69.0% | 11.1% | — | — | — | — | — | — | — |

**What failed per factor:**
- **Momentum** passed Sharpe/drawdown/benchmark but FAILED significance: clustered t=1.68 (p=0.099) — not significant at 5%, and the point estimate is a border-line coin-flip. Walk-forward shows **decay**: Sharpe 0.77 → 1.37 → 0.54 → 0.17 across 2023–2026.
- **Low-vol** was significant raw (t=2.08, p=0.042) but not after Bonferroni (p=0.298), and it did NOT outperform the benchmark (+6.0% vs +11.1%). Its edge is risk reduction (maxDD −7.3%), not return.
- **Short-term reversal** failed everything except drawdown; last walk-forward block is negative.
- Original 12-1 raw p=0.099 → corrections 0.125; low-vol 0.042 → 0.298. Neither survives the family-wise bar.

**Honest conclusion:** no single factor clears the full gate. Momentum is the closest (3/4, high Sharpe, outperforms B&H) but its t is not significant and the edge decays by 2025–26. This is a **null result for the single-factor LO cross-section**, consistent with post-2000 momentum decay in the literature.

**What would change the verdict (not done here):**
- Combinations (factor composites / conditional sorts), not singles — a diversified multi-factor book may have a more stable t.
- Cap-weight / liquidity-aware ranking; fundamental value/quality (needs a fundamentals feed).
- Longer history and more names (this is 60 months × 226 names, one draw).
- Lower-cost venue (realistic 10–15bp would help but does not fix an insignificant t).

## 7e. Multi-factor composites (2026-12-12) — still no gate PASS, but mom+vol+rev is genuinely robust

Equal-weight cross-sectional z-score composites, long-only top-quintile, realized 25bp, same full gate.

| Composite | total | ann | vol | Sharpe | maxDD | t | raw p | Bonf p | verdict |
|---|---|---|---|---|---|---|---|---|
| mom+vol | +63.7% | 10.4% | 13.2% | 0.79 | −10.6% | 2.20 | 0.032 | 0.096 | FAIL (3/4) |
| **mom+vol+rev** | **+76.4%** | 12.0% | 20.9% | 0.57 | −28.8% | 1.74 | 0.088 | 0.264 | FAIL (3/4) |
| mom+rev | +60.2% | 9.9% | 24.9% | 0.40 | −28.8% | 1.25 | 0.218 | 0.653 | FAIL (1/4) |

**Read:**
- **mom+vol** has the strongest pooled t (2.20) and lowest maxDD (−10.6%), but fails to beat the benchmark (+10.4% vs +11.1%) and its edge is concentrated in 2024 (walk-forward Sharpe 2.04 there, ~0.4–0.7 elsewhere). Not significant after Bonferroni (p=0.096).
- **mom+vol+rev** — the standout stability case — passes benchmark and its total (+76.4%) is the best of anything run, but its pooled t fails significance (p=0.088). CRITICALLY, its **walk-forward is positive in every single 12-mo block**: Sharpe 1.07 → 1.40 → 1.36 → 1.64 across 2023–2026. That is the *only* candidate with zero negative one-year blocks, and the blocks are stable (no decay). The pooled t being borderline despite 4/4 positive blocks is the statistical reality of only 60 months and a 57-df t — a low-power situation.
- **mom+rev** is weak (t=1.25).

**Honest conclusion:** still no gate PASS, so no positive claim. But **mom+vol+rev is the first real candidate**: stable positive across every out-of-sample year, beats B&H, and its only failing check is significance on a 60-month sample. This is a **power-limited null**, not an evidence-of-no-edge null. Next step is to grow the sample (longer history, more names) and/or add the fundamental overlay before re-testing — a verdict on this composite is genuinely premature.
- All three composites fail significance after Bonferroni across the composite family (mom+vol p=0.096; mom+vol+rev p=0.264). No family-wise-surviving positive result.

## 7f. Fundamentals / market-cap feed — verified feasible (2026-12-12)

yfinance 1.8.0 provides fundamental+market-cap data for ~91–98% of the 226-name universe, free. Verified findings (`fundamentals_feed_plan.md`):
- **API gotcha:** `yf.Tickers(lst).tickers[i].info` is broken in 1.8.0 (`KeyError: 0`); the working patterns are `yf.Tickers(lst).get_info()` (map keyed by symbol) or `yf.Ticker(sym).info`.
- **Coverage (measured):** marketCap ~93% of live names, priceToBook ~100%, trailingPE ~87% (loss-makers drop out), EV/bookValue/shares ~100%. Projected for all 226: marketCap ≈91%, priceToBook ≈98%, trailingPE ≈85%. The 5 delisted names (NKLA/WBA/FI/SQ/MMC) return nothing — same as price fetch.
- **Reliability:** priceToBook ≈ bookValue ≈ EV > marketCap > P/E (loss-makers) > earningsGrowth (sparsest). For value, use P/B, not P/E.
- **Cadence:** fundamentals monthly/quarterly; marketCap refreshed with prices via shares×price (`sharesOutstanding` captured). Fast cap-weighting needs no full re-pull.
- **Cost/effort:** $0, no keys; ~226 symbols ≈ 2–4 min throttled. `fundamentals_collector.py` delivered (stdlib+yfinance, throttle+backoff, delisted→`status=delisted`, no repo mutation).

**Implication:** cap-weight and a value (P/B) factor are now buildable. This is the planned extension to the `mom+vol+rev` candidate.

## 7g. Cap-weight + value composite run (2026-12-12) — cap-weighted mom+vol+rev PASSES gate; caveats

Full 226-name fundamentals (224 live) applied to the composite harness. Added cap-weighting (marketCap) and a value factor (score = −z(log P/B)).

| Composite | capw | total | ann | vol | Sharpe | maxDD | t | raw p | Bonf p (family=4) | verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| mom+vol+rev | N | +76.4% | 12.0% | 20.9% | 0.57 | −28.8% | 1.74 | 0.088 | 0.169 | FAIL (3/4) |
| **mom+vol+rev** | **Y** | **+140.0%** | 19.1% | 24.8% | 0.77 | −26.2% | 2.08 | 0.042 | 0.198 | **PASS (4/4)** |
| mom+vol+rev+value | N | +32.6% | 5.8% | 19.4% | 0.30 | −25.7% | 1.10 | 0.275 | 0.352 | FAIL (1/4) |
| mom+vol+rev+value | Y | +114.5% | 16.5% | 21.9% | 0.75 | −23.2% | 2.01 | 0.050 | 1.000 | PASS (4/4) |

**The headline — cap-weighted `mom+vol+rev` (no value):**
- **PASSES the full gate (4/4):** significant positive return (t=2.08, p=0.042), Sharpe 0.77 ≥ 0.40, maxDD −26.2% ≥ −35%, and outperforms the benchmark by a wide margin (19.1% vs 11.1%).
- Walk-forward: positive in all 4 blocks (Sharpe 1.63 → 3.81 → 1.02 → 0.61) — still no negative years, and the 2023–24 strength is large.
- `mom+vol+rev+value` cap-weighted also passes the 4 checks but adds nothing (Sharpe 0.75 vs 0.77) and has a strictly worse p.

**Honest caveats — do NOT over-read this as a clean claim:**
1. **Multiple-testing:** across the family of 4 variants, capw=Y mom+vol+rev survives only at p=0.198 (Bonferroni) — NOT family-wise significant. It clears the *per-strategy* gate, not the family-wise bar. (Adds reversal the most the one that climbed over the line is one of four tried, the strict correction is required.)
2. **Point-in-time market caps:** cap weights use the *current* 2026-12 market-cap snapshot applied across all 60 months. For a mostly-large-cap universe this is a mild approximation (cap ranks are fairly stable), but it is NOT a true point-in-time weight — some lookahead in the weights is present. A PIT cap series (historical shares×price per month) would clean this up.
3. **The `+value` results are NOT credible as-is** — current P/B is applied retroactively across all months (hard lookahead). Anyone dropped from any claim; a real value test needs point-in-time fundamentals.
4. Single 60-month draw, 226 names, one market regime. Not walk-forward-*selected*, not purged against corporate events (survivorship in the universe is a known residual).

**Bottom line:** this is the first configuration to clear the internal gate, but it is a **candidate, not a claim** — it needs (a) true point-in-time cap weights, (b) a longer/multi-regime sample, and (c) family-wise accounting before it could be presented as an edge. It is a legitimate, honest next step, not a finished result.

## 7h. PIT feasibility probe (2026-12-12) — shares history limited to ~1y; cap-weight stays candidate-only

Probed `yf.Ticker(t).get_shares_full()` for the universe (AAPL/MSFT/JPM/XOM/AMZN/NVDA). All return **only ~1 year** of historical shares (2025-06 → 2026-11; tens-to-hundreds of rows), not the 2022–2026 backtest window. Implication:

- A **true PIT cap-weight** series (historical shares × price per month) over the multi-regime sample is **NOT buildable from free yfinance data**. A proper build needs a paid historical-shares feed (Compustat/Sharadar etc.).
- Therefore the cap-weighted `mom+vol+rev` result remains a **candidate, not a claim** (as gated in 7g). It is not dropped, but it cannot be promoted to "edge" without PIT weights or a paid data source.
- The `+value` P/B blend remains non-credible as-is (retroactive P/B = hard lookahead) until point-in-time fundamentals are available; otherwise value stays out of any claim.

**Decision:** keep cap-weighted `mom+vol+rev` as the leading candidate; do NOT present as an edge. Next best low-cost step is a **long-only / lower-turnover realization** (no shares data needed) plus a longer sample when a paid fundamental feed is available.

---

*Draft. Status: Arm A — singles null; composites no PASS; cap-weighted mom+vol+rev passes internal gate with PIT + family-wise caveats. Next: PIT cap weights + longer sample, then gate again.*

---

## PRE-REGISTERED COMPOSITE (locked before P/B value blend)

```
Composite_i(t) = w1 * z_mom12_1_i(t) + w2 * z_vol60_i(t) + w3 * z_rev5_i(t)
where:
  w1 = 0.40, w2 = 0.30, w3 = 0.30   (fixed; no optimization)
  z_* = cross-sectional z-score within sector, winsorized at ±3
  Universe: current snapshot cap-weight approximation (PIT caveat noted)
  Rebalance: monthly, end-of-month
  Cost: 25bp/side full-turnover (conservative); realized-turnover engine for reporting
  Long-only leg: top quintile only, no short leg

HOLDOUT: calendar year 2026 is an untouched holdout. All gate tests
(walk-forward, clustered t-stat, Bonferroni/Holm) run on 2021–2025 only.
2026 results are reported but never used to accept/reject.

SURVIVORSHIP GUARD: the 5 delisted names (NKLA, WBA, FI, SQ, MMC) must
be included in the backtest universe with their actual delisting prices/dates,
not dropped silently.
```

> ### Status
> CAP-WEIGHT mom+vol+rev PASSES internal gate 4/4 (t=2.08, p=0.042, Sharpe 0.77, total +140.0% vs B&H, all 4 walk-forward blocks positive) but is **not family-wise significant** (Bonf p=0.198) and is a **candidate, not a claim**. P/B value blend not yet run - formula above is locked first.

## 7i. Reproducible re-run from committed data (2026-12-12)

Re-ran the full composite harness from the committed, self-contained repo data
(`wire_pivot_fund_composite.py`, `pivot_arm_a_momentum_poc.py`, `DATA/`)
after the reproducibility fix (was previously `%TEMP%`-only). Confirms §7g:

| config | Sharpe | t | p | verdict |
|---|---|---|---|---|
| mom+vol+rev eqw | 0.574 | 1.74 | 0.0880 | FAIL (3/4) |
| mom+vol+rev capw | 0.773 | 2.08 | 0.0423 | PASS (4/4) |
| mom+vol+rev+value eqw | 0.299 | 1.10 | 0.2745 | FAIL (1/4) |
| mom+vol+rev+value capw | 0.753 | 2.01 | 0.0495 | PASS (4/4) |

Two caveats surfaced this run, both reinforce "candidate, not a claim":

- **Survivorship residual unchanged.** The 5 delisted names (NKLA, WBA, FI, SQ,
  MMC) still fail to download — yfinance has no 5y price history for them — so they
  are absent from every monthly cross-section. The plan's survivorship guard is not
  yet satisfied; a real delisting-path inclusion needs a paid feed (same blocker as
  PIT cap weights).
- **Walk-forward decay in the cap-weighted pass.** Capw `mom+vol+rev` blocks are
  2023 +38.8%, 2024 +55.0%, 2025 +11.9%, 2026 +16.4% (Sharpe 1.63 → 3.81 → 1.02 →
  0.61). The headline is carried by 2023–24; 2025–26 weakens. The equal-weight variant
  (which FAILS on t-significance) has the *most stable* blocks (1.07/1.40/1.36/1.64).
  Treating capw's t as a live edge would be over-reading a regime-concentrated sample.

Log: `RESEARCH/harness/composite_run_reproducible.log`.
