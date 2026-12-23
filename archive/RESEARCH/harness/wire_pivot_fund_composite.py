#!/usr/bin/env python3
"""Arm A — cap-weighted + value-augmented composite through the full gate.

Consumes the fundamentals collector's `fundamentals_latest.csv` (ticker, ...,
marketCap, priceToBook, ...). Adds:
  - cap-weighting within the top-quintile book (weight ∝ marketCap) instead of
    equal weight;
  - a VALUE factor (score = -z(log(P/B)); high = cheap) combinable with the
    price-based factors.

Book construction mirrors §7d/§7e; gate is identical (clustered t, walk-forward
blocks, Bonferroni across the composite family).
"""
from __future__ import annotations

import math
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

COST_BP = 25.0
TURNOVER = "realistic"
Q = 0.20

FACTORS = {
    "momentum_12_1": f.momentum_12_1,
    "low_vol": f.low_vol,
    "short_term_reversal": f.short_term_reversal,
}

# composites to run (each can be cap- or equal-weight)
COMPOSITES = {
    "mom+vol+rev": ["momentum_12_1", "low_vol", "short_term_reversal"],
    "mom+vol+rev+value": ["momentum_12_1", "low_vol", "short_term_reversal", "value"],
}

GATE_CFG = {
    "annualization": 12,
    "risk_free_rate": 0.0,
    "alpha": 0.05,
    "min_sharpe": 0.40,
    "max_drawdown": -0.35,
}

FUND_CSV = Path(__file__).resolve().parent.parent.parent / "DATA" / "fundamentals" / "fundamentals_latest.csv"


def load_fundamentals():
    if not FUND_CSV.exists():
        raise FileNotFoundError(f"fundamentals csv not found: {FUND_CSV}")
    df = pd.read_csv(FUND_CSV)
    df["marketCap"] = pd.to_numeric(df.get("marketCap"), errors="coerce")
    df["priceToBook"] = pd.to_numeric(df.get("priceToBook"), errors="coerce")
    return df


def value_factor(monthly, fdf):
    """Value score = -z(log(P/B)); higher = cheaper. Constant across months
    (fundamentals are a single snapshot in this harness)."""
    pb = fdf.set_index("ticker")["priceToBook"]
    keep = [t for t in monthly.columns if t in pb.index and pd.notna(pb.get(t)) and pb.get(t) > 0]
    score = pd.Series(0.0, index=monthly.columns)
    if keep:
        logpb = np.log(pb[keep])
        z = (logpb - logpb.mean()) / (logpb.std(ddof=0) if logpb.std(ddof=0) > 0 else 1.0)
        score[keep] = -z.values
    return score


def composite_z(factors: dict, names, monthly, fdf):
    zs = []
    for n in names:
        if n == "value":
            zs.append(pd.DataFrame(value_factor(monthly, fdf).to_dict(), index=monthly.index).reindex(columns=monthly.columns))
        else:
            z = f.zscore_cross_sectional(factors[n])
            zs.append(z)
    zs = [z for z in zs if z is not None]
    comp = pd.concat(zs).groupby(level=0).mean()
    return comp


def build_book_returns(monthly, factor_df, capw, fdf):
    cap = pd.Series(0.0, index=monthly.columns)
    if capw and fdf is not None:
        m = fdf.set_index("ticker")["marketCap"]
        cap = m.reindex(monthly.columns).fillna(0.0)

    W = pd.DataFrame(0.0, index=factor_df.index, columns=factor_df.columns)
    for ts, row in factor_df.iterrows():
        valid = row.dropna()
        if len(valid) < 10:
            continue
        sel = valid.sort_values(ascending=False).index[: max(1, int(round(len(valid) * Q)))]
        if capw:
            w = cap[sel].copy()
            if w.sum() <= 0:
                w = pd.Series(1.0, index=sel)
            W.loc[ts, sel] = (w / w.sum()).values
        else:
            W.loc[ts, sel] = 1.0 / len(sel)
    strat, _ = p.backtest(monthly, W, COST_BP, TURNOVER)
    return strat


def main() -> int:
    tickers = p.load_universe()
    print(f"universe: {len(tickers)} symbols")
    closes = p.fetch_closes(tickers)
    print(f"closes: {closes.shape} ({closes.index[0].date()} -> {closes.index[-1].date()})")
    monthly = p.monthly_frames(closes)
    bench = monthly.pct_change().mean(axis=1).reindex(monthly.index)

    fdf = load_fundamentals()
    cap_cov = fdf["marketCap"].notna().mean()
    pb_cov = fdf["priceToBook"].notna().mean()
    print(f"fundamentals: n={len(fdf)} marketCap_cov={cap_cov:.0%} priceToBook_cov={pb_cov:.0%}")

    factors = {n: factory(monthly) for n, factory in FACTORS.items()}
    results = {}
    tvals = {}
    for name, names in COMPOSITES.items():
        for capw in (False, True):
            label = f"{name} [capw={'Y' if capw else 'N'}]"
            comp = composite_z(factors, names, monthly, fdf)
            strat = build_book_returns(monthly, comp, capw, fdf)
            b = bench.reindex(strat.index)
            report, summary = g.gate_report(strat, b, GATE_CFG)
            results[label] = (strat, summary)
            tvals[label] = summary["t_p_value"]
            print("\n" + "=" * 68)
            print(f"{label}  (LO top-quintile, realized {COST_BP}bp, q={Q})")
            print("=" * 68)
            print(report)

    print("\n" + "=" * 68)
    print("MULTIPLE-TESTING (family of {})".format(len(tvals)))
    print("=" * 68)
    labels = list(tvals)
    raw = np.array([tvals[l] for l in labels])
    bonf = g.bonferroni(raw.tolist(), len(labels))
    holm = g.holm_bonferroni(raw.tolist(), len(labels))
    for i, l in enumerate(labels):
        print(f"  {l:36s} raw p={raw[i]:.4f}  bonferroni={bonf[i]:.4f}  holm={holm[i]:.4f}")

    print("\n" + "=" * 68)
    print("WALK-FORWARD STABILITY")
    print("=" * 68)
    for l in labels:
        strat, _ = results[l]
        splits = g.walk_forward_split(strat, n_periods=12, embargo=3)
        print(f"\n-- {l} ({len(splits)} blocks) --")
        for i, (tr, te) in enumerate(splits):
            blk = strat.iloc[te]
            total = float((1 + blk).prod() - 1)
            ann = (1 + total) ** (12 / len(blk)) - 1 if total > -1 else -1.0
            vol = float(blk.std(ddof=1) * np.sqrt(12)) if len(blk) > 1 else float("nan")
            sh = (ann - 0.0) / vol if vol and vol > 0 else float("nan")
            cum = (1 + blk).cumprod()
            mdd = float((cum / cum.cummax() - 1).min())
            print(f"  block {i:2d}: {blk.index[0].date()}..{blk.index[-1].date()}  "
                  f"total={total*100:+.1f}% ann={ann*100:+.1f}% "
                  f"sharpe={sh:.2f} maxDD={mdd*100:.1f}%")

    print("\n" + "=" * 68)
    print("FINAL READING")
    print("=" * 68)
    for l in labels:
        _, summary = results[l]
        v = "PASS" if summary["verdict"] else "FAIL"
        print(f"  {l:36s} -> {v} ({summary['sharpe']:.2f} Sharpe, "
              f"t={summary['t_stat']:.2f}, p={summary['t_p_value']:.4f})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
