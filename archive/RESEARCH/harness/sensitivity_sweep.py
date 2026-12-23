#!/usr/bin/env python3
"""Sensitivity sweep for the cap-weighted mom+vol+rev candidate.

Tests whether the §7g/§7i internal-gate PASS is robust to the two free
parameters in the harness: the quintile cutoff ``Q`` and the realized
turnover cost ``COST_BP``. Reuses the same library modules (pivot_arm_a,
pivot_factors, pivot_gate) and the same committed data, so the only thing
that changes is the parameterization. This is the honest robustness check:
if the 4/4 verdict flips across a reasonable parameter neighborhood, the
candidate is a parameterization artifact, not an edge.

Reports, for each (Q, cost) cell, the gate verdict plus how many of the four
walk-forward blocks are positive (a stability read).
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "factors"))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "gate"))
import pivot_arm_a_momentum_poc as p
import pivot_factors as f
import pivot_gate as g

GATE_CFG = {
    "annualization": 12,
    "risk_free_rate": 0.0,
    "alpha": 0.05,
    "min_sharpe": 0.40,
    "max_drawdown": -0.35,
}

QS = [0.10, 0.20, 0.33, 0.50]
COSTS_BP = [15.0, 25.0, 40.0, 60.0]

FACTOR_NAMES = ["momentum_12_1", "low_vol", "short_term_reversal"]


def build_book_returns(monthly, factor_df, capw, fdf, q, cost_bp):
    cap = pd.Series(0.0, index=monthly.columns)
    if capw and fdf is not None:
        m = fdf.set_index("ticker")["marketCap"]
        cap = m.reindex(monthly.columns).fillna(0.0)

    W = pd.DataFrame(0.0, index=factor_df.index, columns=factor_df.columns)
    for ts, row in factor_df.iterrows():
        valid = row.dropna()
        if len(valid) < 10:
            continue
        sel = valid.sort_values(ascending=False).index[: max(1, int(round(len(valid) * q)))]
        if capw:
            w = cap[sel].copy()
            if w.sum() <= 0:
                w = pd.Series(1.0, index=sel)
            W.loc[ts, sel] = (w / w.sum()).values
        else:
            W.loc[ts, sel] = 1.0 / len(sel)
    strat, _ = p.backtest(monthly, W, cost_bp, "realistic")
    return strat


def main() -> int:
    tickers = p.load_universe()
    closes = p.fetch_closes(tickers)
    monthly = p.monthly_frames(closes)
    bench = monthly.pct_change().mean(axis=1).reindex(monthly.index)

    fdf = pd.read_csv(Path(__file__).resolve().parent.parent.parent
                      / "DATA" / "fundamentals" / "fundamentals_latest.csv")
    fdf["marketCap"] = pd.to_numeric(fdf.get("marketCap"), errors="coerce")
    fdf["priceToBook"] = pd.to_numeric(fdf.get("priceToBook"), errors="coerce")

    factors = {
        "momentum_12_1": f.momentum_12_1(monthly),
        "low_vol": f.low_vol(monthly),
        "short_term_reversal": f.short_term_reversal(monthly),
    }
    zs = [f.zscore_cross_sectional(factors[n]) for n in FACTOR_NAMES]
    zs = [z for z in zs if z is not None]
    comp = pd.concat(zs).groupby(level=0).mean()

    print("=" * 78)
    print("SENSITIVITY SWEEP — cap-weighted mom+vol+rev (LO, realized turnover)")
    print("=" * 78)
    print(f"grid: Q in {QS}, cost in {COSTS_BP} bp; verdict+WF-positive-blocks (of 4)")
    print()
    print(f"{'Q':>5} {'cost_bp':>8} {'Sharpe':>7} {'t':>6} {'p':>7}  verdict   WF+blocks")
    print("-" * 78)
    for q in QS:
        for cost in COSTS_BP:
            strat = build_book_returns(monthly, comp, True, fdf, q, cost)
            b = bench.reindex(strat.index)
            _, summary = g.gate_report(strat, b, GATE_CFG)
            splits = g.walk_forward_split(strat, n_periods=12, embargo=3)
            pos = 0
            for (tr, te) in splits:
                blk = strat.iloc[te]
                if float((1 + blk).prod() - 1) > 0:
                    pos += 1
            v = "PASS" if summary["verdict"] else "FAIL"
            print(f"{q:5.2f} {cost:8.0f} {summary['sharpe']:7.3f} "
                  f"{summary['t_stat']:6.2f} {summary['t_p_value']:7.4f}  "
                  f"{v:6s}  {pos}/4")
    return 0


if __name__ == "__main__":
    sys.exit(main())
