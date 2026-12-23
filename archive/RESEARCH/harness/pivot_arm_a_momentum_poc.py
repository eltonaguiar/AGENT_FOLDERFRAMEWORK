#!/usr/bin/env python3
"""Arm A proof-of-concept - cross-sectional long-short momentum 12-1 factor book.

Pivot study, 2026-12-12. Canonical (committed) copy of the standalone POC that
was previously developed in %TEMP%. This module is NOT wired into any production
pick/score/gate path.

What it does:
  - Loads the equity universe (config/equity_universe.csv, 226 names) from the
    findtorontoevents repo (canonical source for the universe).
  - Fetches 5y daily closes via yfinance (probed: ~1255 rows/symbol, clean).
  - Builds a monthly cross-sectional momentum 12-1 factor (skip 1 month).
  - Long top-quantile / short bottom-quantile (or long-only), equal-weight,
    monthly rebalance.
  - Cost engine: full-turnover (whole book trades every month) or realistic
    (charge on actual realized turnover = sum |Dw| between rebalances).
  - Compares to total-return buy-and-hold (equal-weight universe).

Usage:
  python pivot_arm_a_momentum_poc.py [--cost-bp 25] [--legs long-short|long-only]
      [--quantile 0.1] [--turnover full|realistic] [--bench "B&H"]
"""
from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import yfinance as yf

# Canonical universe source (findtorontoevents repo config).
UNIVERSE_CSV = Path(r"C:\Users\zerou\findtorontoevents_antigravity") / "config" / "equity_universe.csv"
START = "2022-01-01"      # leave warmup for the 12-1 momentum window
END = "2026-12-11"

MOM_LAG_MONTHS = 1        # skip most-recent month
MOM_WINDOW_MONTHS = 12    # 12-1
REBALANCE = "ME"          # month-end


def load_universe() -> list[str]:
    if not UNIVERSE_CSV.exists():
        raise FileNotFoundError(f"universe csv not found: {UNIVERSE_CSV}")
    df = pd.read_csv(UNIVERSE_CSV)
    df = df[df["include"].astype(str).str.lower() == "true"]
    return sorted(df["ticker"].astype(str).tolist())


def fetch_closes(tickers: list[str], batch: int = 8) -> pd.DataFrame:
    """Fetch 5y daily closes in batches; returns Date x ticker DataFrame."""
    frames = []
    for i in range(0, len(tickers), batch):
        chunk = tickers[i:i + batch]
        df = yf.download(
            chunk, period="5y", interval="1d",
            auto_adjust=True, progress=False, group_by="column",
        )
        close = df["Close"]
        close = close[[t for t in chunk if t in close.columns]]
        frames.append(close)
    out = pd.concat(frames, axis=1)
    out = out[~out.index.duplicated()].sort_index()
    return out[out.index >= START]


def monthly_frames(closes: pd.DataFrame) -> pd.DataFrame:
    """Resample daily closes to month-end (last close of each month)."""
    return closes.resample(REBALANCE).last()


def momentum_factor(monthly: pd.DataFrame) -> pd.DataFrame:
    """12-1 momentum: 12-month return skipping the most recent month.

    At each month-end t, return over [t-13, t-1] calendar months.
    """
    return monthly.pct_change(periods=MOM_WINDOW_MONTHS).shift(MOM_LAG_MONTHS)


def build_legs(mom: pd.DataFrame, q: float, legs: str
               ) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Per-month row: (long_mask, short_mask) for the top/bottom quantile.

    Returns boolean DataFrames aligned to mom. True where the symbol is in the
    top (long) / bottom (short) quantile of that month's cross-section.
    """
    longs = pd.DataFrame(False, index=mom.index, columns=mom.columns)
    shorts = pd.DataFrame(False, index=mom.index, columns=mom.columns)
    for ts, row in mom.iterrows():
        valid = row.dropna()
        if len(valid) < 10:
            continue
        n = len(valid)
        n_sel = max(1, int(round(n * q)))
        ranked = valid.sort_values(ascending=False)
        top = ranked.index[:n_sel]
        longs.loc[ts, top] = True
        if legs == "long-short":
            bot = ranked.index[-n_sel:]
            shorts.loc[ts, bot] = True
    return longs, shorts


def holdings_weights(longs: pd.DataFrame, shorts: pd.DataFrame) -> pd.DataFrame:
    """Signed equal-weight holdings per month.

    Long leg: +1/N_long. Short leg: -1/N_short. Rows are months, columns are
    tickers. This is the dollar-neutral long-short book (or pure-long when the
    short leg is empty).
    """
    W = pd.DataFrame(0.0, index=longs.index, columns=longs.columns)
    for ts, row in longs.iterrows():
        l = row.values.astype(bool)
        s = shorts.loc[ts].values.astype(bool)
        w = np.zeros(len(row), dtype=float)
        n_l = int(l.sum())
        n_s = int(s.sum())
        if n_l:
            w[l] = 1.0 / n_l
        if n_s:
            w[s] = -1.0 / n_s
        W.loc[ts] = w
    return W


def backtest(monthly: pd.DataFrame, W: pd.DataFrame,
             cost_bp: float, turnover_mode: str) -> tuple[pd.Series, float]:
    """Run the monthly book; returns (net returns series, mean monthly turnover)."""
    ret = monthly.pct_change()
    strat = pd.Series(0.0, index=monthly.index)
    prev_w = None
    turnovers = []
    for i in range(len(monthly.index)):
        t = monthly.index[i]
        w = W.loc[t]
        if i + 1 < len(monthly.index):
            t_next = monthly.index[i + 1]
            r_next = ret.loc[t_next]
            valid = (w.notna() & r_next.notna() & (w != 0))
            gross = float((w[valid] * r_next[valid]).sum()) if valid.any() else 0.0
            if turnover_mode == "realistic":
                if prev_w is None:
                    turn = float(np.abs(w.values).sum())
                else:
                    turn = float(np.abs(w.fillna(0).values - prev_w.fillna(0).values).sum())
            else:
                # full-turnover: wipe and rebuild the book each month.
                turn = float(np.abs(w.values).sum())
            cost = (cost_bp / 10000.0) * turn
            strat.loc[t_next] = gross - cost
            turnovers.append(turn)
        prev_w = w.copy()
    avg_turnover = float(np.mean(turnovers)) if turnovers else 0.0
    return strat.dropna(), avg_turnover


def metrics(strat: pd.Series, bench: pd.Series) -> dict:
    total = (1 + strat).prod() - 1
    yrs = len(strat) / 12
    ann = (1 + total) ** (1 / yrs) - 1 if total > -1 else -1.0
    vol = strat.std() * math.sqrt(12)
    sharpe = (strat.mean() / strat.std() * math.sqrt(12)) if strat.std() > 0 else 0.0
    cum = (1 + strat).cumprod()
    dd = (cum / cum.cummax() - 1).min()
    bt = None
    b_ann = None
    if bench is not None:
        bt = (1 + bench).prod() - 1
        b_ann = (1 + bt) ** (1 / yrs) - 1 if bt > -1 else -1.0
    out = {
        "n_months": int(len(strat)),
        "total_return": round(total, 4),
        "annualized": round(ann, 4),
        "ann_vol": round(vol, 4),
        "sharpe": round(sharpe, 3),
        "max_dd": round(dd, 4),
    }
    if bt is not None:
        out["bench_total"] = round(bt, 4)
        out["bench_annualized"] = round(b_ann, 4)
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--cost-bp", type=float, default=25.0, help="one-way cost in bp")
    ap.add_argument("--legs", choices=["long-short", "long-only"], default="long-short")
    ap.add_argument("--quantile", type=float, default=0.1, help="quantile (0.1=decile, 0.2=quintile)")
    ap.add_argument("--turnover", choices=["full", "realistic"], default="realistic")
    ap.add_argument("--bench", choices=["B&H", "none"], default="B&H")
    args = ap.parse_args()

    tickers = load_universe()
    print(f"universe: {len(tickers)} symbols from {UNIVERSE_CSV.name}")

    closes = fetch_closes(tickers)
    print(f"closes: {closes.shape} ({closes.index[0].date()} -> {closes.index[-1].date()})")

    monthly = monthly_frames(closes)
    mom = momentum_factor(monthly)
    print(f"momentum 12-1 factor: {mom.shape} (non-null {int(mom.notna().sum().sum())})")

    longs, shorts = build_legs(mom, args.quantile, args.legs)
    W = holdings_weights(longs, shorts)
    avg_pos = int((W != 0).sum(axis=1).mean())
    n_long = int(longs.sum().sum())
    n_short = int(shorts.sum().sum())
    print(f"legs={args.legs} q={args.quantile}: long {n_long} slots, short {n_short} slots, avg {avg_pos} positions/month")

    strat, avg_turnover = backtest(monthly, W, args.cost_bp, args.turnover)
    print(f"turnover mode={args.turnover}: mean monthly turnover {avg_turnover:.3f} (100% = wipe/rebuild)")

    bench = None
    if args.bench == "B&H":
        bench = monthly.pct_change().mean(axis=1)

    m = metrics(strat, bench)
    print("\n=== RESULT ===")
    print(f"cost {args.cost_bp:.0f}bp/side on {args.turnover} turnover; {args.legs} {args.quantile:g} momentum 12-1")
    for k, v in m.items():
        print(f"  {k}: {v}")

    print("\n=== GATE (honest caveat) ===")
    print("  - This POC is NOT walk-forward/purged/embargoed yet.")
    print("  - It is NOT Bonferroni-corrected across the family of tests.")
    print("  - t-stat is descriptive; it is a single factor book, not a claim.")
    print("  - Full gate (walk-forward + purge + date-clustered t + Bonferroni)")
    print("    is required before any positive claim; this POC only checks")
    print("    whether the cross-sectional machinery runs and is sane.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
