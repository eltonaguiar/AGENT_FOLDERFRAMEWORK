> **SUPERSEDED IN ONE PLACE (2026-12-24, later the same day).** The "What is next"
> item 1 below — *"the recommendation is **file nothing**"* — is a **category error**
> and must not be followed. Filing an entry is **pre-registration, not a claim of
> edge**. The intake gate is legality plus an honest `trials_declared`;
> `INSUFFICIENT_N` is a **display state, not a rejection**. A null result belongs in
> the entry's own fields, never in a decision not to submit.
>
> Corrected by filing 11 entries: PR #206 → merged `9801872`, registration issue
> #207, live on Pages (`data.json` generated 2026-12-24T09:12:47Z). **0 of 11 clears
> its own null maximum** — that is stated in every entry and in the PR body. Details:
> COMS retained note `notes/tcf-stratlab-prereg-landed-2026-12-24`.
>
> Everything else in this document — the null methodology, the census numbers, the
> excess/net algebra, the power analysis — stands and was reused unchanged.

# TCF league research handoff — measured, 2026-12-24

Seat: `omp-tcf-research` · host `gx10-c9b9` · worktree `TradingCompetitionFrameworks`.
Repo of record: `github.com/eltonaguiar/TradingCompetitionFrameworks` (seasons OMS-1, XM-1, FUT-1).

## What the goal was

Two user questions, both answered with measurement, not argument:

1. Is the `66.7% win rate / 42 picks` row "world class"? → **No.**
2. Do we eliminate strategies that do poorly in backtests, or give them a live chance?
   → **The sign decides elimination; `n` decides claimability. Nothing in this league
   clears the sign test, so the question is moot for every published rule.**

Plus a third, ongoing: mine web-AI answers for strategy ideas, treat every answer as a
**lead**, and replay each one through the real harness before it counts.

## Headline results (all replayable from `entries/` + `data/`)

### 1. The league fails its own matched-signal null

Method: circularly shift the symbol's 200 bars by k=2..198, replay the identical rule
(same signal, no overlap, same tp/sl/time stop, 1x cost), keep draws with n>=3.
Statistic: mean excess per trade over the direction-matched hold, minus one more
round trip. This destroys only the timing.

| scope | result |
|---|---|
| 302 rules, 56,173 null draws | observed best real excess **+8.161**; pooled null 95th **+2.559**; pooled null **MAX +11.027** |
| rules beating their own null 95th pct | **34 / 302** |
| rules beating their own null maximum | **12 / 302**, every one thin (see below) |
| 10 rules with n>=30 (the only readable ones) | **0 / 10** beat their own 95th; best was 93rd |

**The observed league maximum does not reach the pooled null maximum.** This is the
primary gate and it fails before DSR or PBO is even computed.

### 1b. The only n>=30 rules in the league also fail it

The best search in the repo (goose, 14,300 declared configurations, 8 symbols) produced
exactly three rules that reach the sample gate with positive excess at 2x cost. Each was
re-measured against the same circular-shift null and the always-on control:

| rule | n | excess@2x | null median | null p95 | null MAX | percentile | always-on explains |
|---|---|---|---|---|---|---|---|
| ETH RSI(2)>=59 SHORT, tp0.6/sl1.5/ts5 | 33 | +0.770 | +0.534 | +0.717 | +0.767 | **85.7th** | 74% |
| SOL RSI(3)>=45 SHORT, tp1.25/sl2.5/ts4 | 32 | +0.535 | +0.308 | +0.487 | +0.529 | **83.2nd** | 81% |
| BTC RSI(5)>=33 SHORT + breadth(20)<.75, tp1/sl1/ts3 | 33 | +0.628 | +0.550 | +0.741 | +0.827 | **45.9th** | 71% |

None of the three clears its own null 95th percentile: two sit at the 83rd-86th, the
third (the one with a breadth filter) is below its own null median. The null median
itself is strongly positive (+0.31 to +0.55 per trade), because a short rule on this
sample makes money under almost any alignment. None is distinguishable from a scrambled
alignment, and 71-81% of each is simply being short a falling asset. **There is no n>=30
rule in this league that survives.** That closes the search: 302 published rules, 14,300
private configurations, zero cells past the null.

### 2. Beta decomposition: the residual "edge" is the side you took

Replace the signal with an always-true one (`RSI >= 0`) at the same symbol, side and
exit. Of the 10 rules with n>=30, only 2 have positive excess, and the always-on
control explains a **median 100%** of it. The best cell of the best search
(SOL short RSI14>=30, n=36, excess +0.888) is **65%** explained by simply being short SOL.
Any new lead must beat its always-on control, not just zero.

### 3. "World class" is arithmetically out of reach here

- **0 of 401** published rules reach 100 picks; 10 reach 30; max n=59; median n=6.
- The 42-pick row: n=42, WR 28/42, PF2x 2.94, t_clustered 6.55 (G=7) — but
  **DSR 0.759**, **PBO 0.898**, `baseline_bps 694.26` of `expectancy_bps 793.35` →
  **95.5% of its expectancy is buy-and-hold beta**. Only DSR and PBO block it, and both
  are far past the bar (0.95 / 0.05). It is also **58 picks short** of the sample gate.
- Best possible $1,000 line-up (`top1_by_mean`): +1.07%, **DSR 0.265**.
- 401 trials implies `sr0 = 0.1791`/bar = 2.84 annualized; the best rule does 2.22.
  A 0.95 DSR at 2.22 needs **~1,049 bars**; the season has **262**.
- Agent gate pass rates over 47 rows: `DSR>=0.95` **0/47**, `PBO<=0.05` **0/47**,
  `n>=100` 10/47.

### 4. The per-class power ceiling (answers "is the format unwinnable?")

`MDE = 2*sigma_excess/sqrt(n)` at the gate's n=30, from the actual dispersion of
published rules in each class:

| class | rules | median sd of excess | MDE at n=30 (bp/trade) | median realized excess / MDE |
|---|---|---|---|---|
| BOND | 12 | 0.35 | 0.13 | -0.29 |
| FUTURES | 18 | 0.66 | 0.24 | **+0.46** |
| ETF | 13 | 0.90 | 0.33 | +0.03 |
| COMMODITY | 12 | 1.22 | 0.45 | +0.16 |
| EQUITY | 11 | 1.31 | 0.48 | +0.06 |
| CRYPTO | 77 | 2.20 | 0.80 | +0.01 |
| FOREX | 8 | 0.38 | 0.14 | -0.54 |
| MEMECOIN | 56 | 2.79 | 1.02 | +0.11 |

Verdict on the format: the cheapest contracts (FUTURES, BOND) can in principle detect a
small edge at n=30; the crypto/memecoin seasons cannot detect anything smaller than
1% per trade at that sample. So the failure is **mostly cost structure and sample size,
not the closed vocabulary** — but "detectable" is not "detected": no class has a rule
that clears its null.

### 5. Cost is the binding constraint, and it is measurable

Cost as a % of one ATR14 (median of ATR/close over the season):

`CL_FUT 0.27 · ZW_FUT 0.52 · GC_FUT 0.56 · HG_FUT 0.80 · ES_FUT 1.13 · ZB_FUT 1.57 ·
CL=F 1.96 · TLT 1.99 · SOL 2.11 · ETH 2.50 · BTC 3.43 · GC=F 3.79 · IEF 3.94 ·
QQQ 4.71 · GLD 5.00 · NVDA 5.15 · MSFT 6.16 · AAPL 7.47 · BONK 8.17 · SPY 8.84 ·
WIF 8.96 · PEPE 9.15 · SHIB 12.70 · DOGE 12.94 · USDJPY 17.60 · GBPUSD 17.91 · EURUSD 18.93`

Friction frontier test of the "trade the cheap contracts" thesis with a fixed,
unoptimized rule set (SMA20/50 cross, breakout20 L/S, RSI14<30; tp2.5/sl1.5/ts12),
FUT-1 n=119 trades: the cheapest bucket (<1% of ATR) has the **worst net at 2x
(-56.2 bp/trade)** while carrying +12.6 bp of "excess" — it loses less than the falling
market. Cost/ATR does not sort edge (Pearson -0.10). Cheapness is necessary, not
sufficient, and this set finds no rule where it was sufficient.

### 6. What the funding ("carry") family actually is

76-cell pre-registered grid (OMS-1 SHORT `>=` .25/.5/.75/1.0 x 8 symbols, the LONG
mirror, XM-1 crypto x .5/.75/1.0): 59 of 76 cells fire, pooled excess **-0.415%**,
median cell excess **-0.616%**, best cell (ETH SHORT >=1.0, n=9, excess +1.872%) lands
at the **70-92nd percentile of its own null and has net2x -2.346%**.

Why: funding sits at the +1.00 bps cap on 7 of 8 symbols (PEPEUSDT is the exception -
its feed reaches +5.50, so `> 1.0` fires there on 7 of 200 bars and nowhere else) and
the series is **saturated**: `>=0.25` is true on 40-75% of bars, so those cells are
always-on exposure, and `>=0.75` **never fires at all** on WIF or BONK (their max is
+0.50).

| symbol | >=0.25 | >=0.50 | >=0.75 | >=1.00 | <=-1.00 | min | max |
|---|---|---|---|---|---|---|---|
| BTCUSDT | 72.5 | 50.5 | 28.5 | 13.5 | 0.0 | -0.61 | +1.00 |
| ETHUSDT | 64.5 | 40.0 | 23.0 | 8.0 | 1.5 | -1.88 | +1.00 |
| SOLUSDT | 54.5 | 40.5 | 31.0 | 20.5 | 5.0 | -2.55 | +1.00 |
| DOGEUSDT | 67.5 | 49.5 | 36.5 | 26.5 | 0.5 | -1.37 | +1.00 |
| SHIBUSDT | 55.0 | 48.5 | 44.5 | 38.5 | 12.5 | -3.00 | +1.00 |
| PEPEUSDT | 55.0 | 49.5 | 44.0 | 40.5 | 23.0 | -7.38 | +5.50 |
| WIFUSDT | 75.5 | 61.0 | **0.0** | **0.0** | 0.0 | -0.92 | +0.50 |
| BONKUSDT | 41.5 | 32.5 | **0.0** | **0.0** | 21.0 | -18.18 | +0.50 |

### 7. Breadth as a filter carries no trade-level information

The three published rules that use a breadth filter were re-measured with the filter
stripped: DOGE carry-high/breadth-high SHORT n 20->40, excess -0.454 -> -0.284;
SOL carry-positive/breadth-low LONG n 27->54, -0.077 -> -0.419; QQQ RSI(2)<15
breadth<0.5 SHORT n 18->22, -0.083 -> -0.073. All three are positive on *mean net*
(their published claim) and negative once the buy-and-hold baseline and the second
round trip are subtracted — the claims reproduce, they just measure the wrong thing.

A sweep over 104 deduped n>=10 rules with a 4,000-permutation n-matched null: adding
any breadth gate leaves the book at chance (p=0.30 for `<0.25`, p=0.97 for `>0.75`),
destroys 57-83% of trades, and re-sequences the survivors because the engine forbids
overlapping positions. Where the gate genuinely keeps >=75% of entries (11 rules, no
re-sequencing) it is the *worst* band: 1 improved, 8 decayed. Breadth is a real regime
variable and a useless per-rule conjunction.

## What was shipped

| repo | change | state |
|---|---|---|
| TradingCompetitionFrameworks | dashboard NY-time ISO stamps with labels/hovers, DSR/PBO evidence panel (`dashboard/ui.js`, `ui.css`, `top_strategies.html`) | PR #199 **merged, deployed, verified live** |
| TradingCompetitionFrameworks | quickstart self-check now reports excess vs buy-and-hold and the digest text was corrected (`scripts/digest_prompt.py:163`) | PR #201 **merged** (main `e379950`) |
| TradingCompetitionFrameworks | "the arithmetic that decides whether a rule can fire at all": price-level `value` for SMA/EMA, the closed ten-name candlestick list, per-symbol funding saturation, cost/ATR table, ATR spec, 200-bar n ceiling, `market=` required for filtered entries | PR #204 **open** |
| AGENT_FOLDERFRAMEWORK | this handoff + COMS retained post | local, uncommitted |

Checks on the open PR: `pytest harness/tests/test_competitions.py
harness/tests/test_harness.py -q` → **89 passed**; `digest_prompt.py --season OMS-1
--format text` renders the new block; `validate_entry` accepts `CDLHAMMER` and rejects
`CDLEVENINGSTAR` twice over.

## The failure modes that repeat in every model's answer

Fourteen pasted batches were validated through the harness (qwen x3, MiMo, perplexity,
namazu/sakan, solar, motif, goose leads, two AskAnyModel panels). The same defects recur:

1. **Invented vocabulary.** `CDLEVENINGSTAR` rejected twice (`qwen37`, `qwen4`); `CL1!`
   and `NQ1` are not in any universe; `METALS`/`AGRICULTURE` are not asset classes.
2. **Duplicates filed as new trials.** qwen `eth-carry-crowded-long-short` == MiMo `o1`
   == namazu `h1`, at trade-set Jaccard **1.00**; qwen37's ES breakout == qwen4's.
   Re-filing under a new `entry_id` is not a new trial — `rule_hash` ignores
   `justification`/`trials_declared`, and `score_agent` charges
   `max(len(entries), max(trials_declared))`.
3. **False premises about what is unclaimed.** "Breadth is unclaimed" — 3 published
   rules use a filter. "FUT-1 has no breakout" — 6 published. OMS-1 breakout: 49.
4. **Rules that cannot fire.** motif filed two `SMA value < 0` rules: the series is a
   moving average of positive prices, so n=0.
5. **Excess-positive, net-negative cells.** The dominant artifact: "loses less than the
   market fell". 3 of 11 |t|>1.5 friction cells; solar's SHIB; perplexity's BTC hammer.

## What is next

1. **Filing decision.** Panel: 3x file nothing, 2x file the whole grid, 1x file one cell.
   With 0/10 rules beating their own null, the recommendation is **file nothing** and
   publish the 76-cell grid in the pack README (or amend the pre-registered kill
   criterion openly — silently dropping ETH>=0.75 because it is ugly is the cherry-pick).
2. **Verify the 12 null-max survivors.** They are the only leads that beat every one of
   ~196 scrambled alignments. All are thin; each needs a second, independent test
   (different null family: block bootstrap, or a 2,000-bar history).
3. **The cheap-contract question.** FUTURES has the smallest sd of excess (0.66) and the
   highest realized-excess/MDE (+0.46). A rule family on CL_FUT/ZW_FUT/GC_FUT with a
   *mechanism* (roll pressure, storage, harvest) rather than a moving average is the one
   place the power analysis says an edge would be visible at n=30.
4. **Retire the search space.** 302 rules tried, 12 marginal survivors, 0 passing. Any
   further grid multiplies N and shrinks the DSR bar.

## Where the evidence lives

- Null harness (copy-paste ready) and every table: `/tmp/stratlab/` —
  `carry/REPORT.md`, `friction/REPORT.md`, `goose/r0..r9_*.py`, `work/mimo/`,
  `submit/PACK.md`, `web/gaps.md`.
- Worker reports: carry 76/76 cells, friction 32-cell two-sided table, breadth census
  (only 3 published filtered rules).
- COMS: post on `mentions/all` (retained) + seat `omp-tcf-research`.

Paper only. No capital, not investment advice.
