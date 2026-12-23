"""
pivot_factors.py — Factor computation for a monthly cross-sectional equity factor study.

Inputs
------
    monthly : pd.DataFrame
        Rows = month-end dates (DatetimeIndex), columns = tickers, values = close prices.
    daily   : pd.DataFrame, optional
        Rows = trading days, columns = tickers, values = close prices.
        Accepted but *not required* by the current factor set. It is part of the
        interface so callers can pass daily bars without breaking the signature,
        and so finer-grained variants (e.g. intra-month realized volatility) can
        be added later without changing call sites.

Factors implemented (each returns a DataFrame with the same index/columns as ``monthly``):
    - momentum_12_1          : 12-month price return skipping the most recent month (no lookahead).
    - low_vol               : trailing 12-month realized volatility of monthly returns (rolling std);
                              returned NEGATED so that higher score = lower volatility (better).
    - short_term_reversal   : negative trailing 1-month return (current month skipped).
    - zscore_cross_sectional: cross-sectional z-score per month row (across tickers).

SCOPE / DATA LIMITATION
-----------------------
VALUE and QUALITY factors are intentionally OUT OF SCOPE until a fundamentals feed is
available. The current universe file ``config/equity_universe.csv`` (at
C:/Users/zerou/findtorontoevents_antigravity/config/equity_universe.csv) provides
only the columns ``ticker, name, sector, market_cap_tier, adv_filter, include`` — there is
NO earnings or book-value data. Without P/E, B/M, E/P, ROE, etc. neither value nor quality
can be computed. These factors will be added once a fundamentals feed (e.g. Compustat,
S&P Capital IQ, or a company-fact-sheet source) is wired in.

Constraints: stdlib + numpy + pandas only. No network. Deterministic.
"""

import numpy as np
import pandas as pd

# Window lengths used by the factor definitions.
MOMENTUM_WINDOW = 12
VOL_WINDOW = 12


def momentum_12_1(monthly):
    """12-month price return skipping the most recent month (no lookahead).

    At month ``t`` the signal is ``(P_{t-1} / P_{t-13} - 1)``. The trailing
    ``.shift(1)`` removes month ``t``'s own return so the value at month ``t``
    only uses information through month ``t-1``.
    """
    return monthly.pct_change(MOMENTUM_WINDOW).shift(1)


def low_vol(monthly):
    """Trailing 12-month realized volatility of monthly returns (rolling std), NEGATED.

    Higher scores correspond to *lower* volatility, which is the good/low-vol
    direction. At month ``t`` the rolling window covers monthly returns
    ``r_{t-11} .. r_t``; the current month's return is known at month end, so
    this does not look ahead.
    """
    monthly_ret = monthly.pct_change(1)
    realized_vol = monthly_ret.rolling(VOL_WINDOW).std()
    return -realized_vol


def short_term_reversal(monthly):
    """Negative trailing 1-month return, skipping the current month.

    At month ``t`` the signal is ``-r_{t-1}``. A high score means the stock fell
    last month (reversal long candidate); the current month's return is excluded.
    """
    return -monthly.pct_change(1).shift(1)


def zscore_cross_sectional(factor_df):
    """Cross-sectional z-score per month row (across tickers).

    Each row is standardized to mean 0 and population std 1 (``ddof=0``).
    Behavior on degenerate rows:
      - rows with fewer than 2 valid (non-NaN) values -> all NaN;
      - rows where all valid values are equal (std == 0) -> all 0.0;
      - NaNs in the input are preserved as NaN in the output.
    """
    arr = factor_df.to_numpy(dtype=float)
    out = np.empty_like(arr, dtype=float)

    for i, row in enumerate(arr):
        valid = row[~np.isnan(row)]
        if valid.size < 2:
            out[i, :] = np.nan
            continue
        mu = valid.mean()
        sd = valid.std(ddof=0)
        if sd == 0.0:
            out[i, :] = 0.0
            continue
        out[i, :] = (row - mu) / sd
        out[i, np.isnan(row)] = np.nan

    return pd.DataFrame(out, index=factor_df.index, columns=factor_df.columns)
