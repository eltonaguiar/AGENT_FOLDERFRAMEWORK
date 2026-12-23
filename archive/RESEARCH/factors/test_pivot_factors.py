"""pytest suite for pivot_factors with tiny synthetic DataFrames."""

import numpy as np
import pandas as pd
import pytest

from pivot_factors import (
    momentum_12_1,
    low_vol,
    short_term_reversal,
    zscore_cross_sectional,
)


def _monthly(n_rows=16, n_tickers=3, start="2023-01-31", seed=0, growth=0.01):
    rng = np.random.default_rng(seed)
    dates = pd.date_range(start, periods=n_rows, freq="ME")
    base = 100.0
    prices = {}
    for c in range(n_tickers):
        drift = growth * (c + 1)
        noise = rng.normal(0, 0.005, n_rows)
        rets = np.exp(drift + noise)
        path = base * np.cumprod(np.concatenate([[1.0], rets]))
        prices[f"T{c}"] = path[:n_rows]
    return pd.DataFrame(prices, index=dates)


# ---------------------------------------------------------------------------
# Shapes
# ---------------------------------------------------------------------------
def test_output_shapes_match_input():
    m = _monthly()
    for f in (momentum_12_1, low_vol, short_term_reversal):
        out = f(m)
        assert out.shape == m.shape
        assert list(out.columns) == list(m.columns)
        pd.testing.assert_index_equal(out.index, m.index)


# ---------------------------------------------------------------------------
# Momentum: no lookahead / lag direction
# ---------------------------------------------------------------------------
def test_momentum_no_lookahead_and_lag_direction():
    g = 0.05
    n = 15
    dates = pd.date_range("2022-01-31", periods=n, freq="ME")
    prices = [100.0 * (1 + g) ** i for i in range(n)]
    # Corrupt the LAST month with a 10x jump — its return must be ignored at row n-1.
    prices[-1] = prices[-2] * 10.0
    m = pd.DataFrame({"A": prices}, index=dates)

    mom = momentum_12_1(m)

    # At final row t = n-1: momentum = P_{n-2}/P_{n-14} - 1 = (1+g)^12 - 1, and it
    # must NOT react to the corrupted final month.
    expected = (1 + g) ** 12 - 1.0
    assert np.isclose(mom.iloc[-1, 0], expected, atol=1e-9)

    prices_normal = [100.0 * (1 + g) ** i for i in range(n)]
    mom_normal = momentum_12_1(pd.DataFrame({"A": prices_normal}, index=dates))
    assert np.isclose(mom.iloc[-1, 0], mom_normal.iloc[-1, 0])

    # Positive drift -> positive momentum at the final row (direction sanity).
    assert mom.iloc[-1, 0] > 0


# ---------------------------------------------------------------------------
# Low vol: rolling std, reversed sign
# ---------------------------------------------------------------------------
def test_low_vol_rolling_std_and_sign():
    m = _monthly(n_rows=20, seed=1)
    lv = low_vol(m)

    ret = m.pct_change(1)
    expected = -ret.rolling(12).std()
    pd.testing.assert_frame_equal(lv, expected)

    # Where defined, the factor is <= 0 (it is -std).
    vals = lv.to_numpy()
    finite = vals[~np.isnan(vals)]
    assert (finite <= 1e-12).all()

    # First 11 rows lack a 12-month history -> NaN there.
    assert lv.iloc[:11].isna().all().all()


# ---------------------------------------------------------------------------
# Short-term reversal: direction and lag (skips current month)
# ---------------------------------------------------------------------------
def test_short_term_reversal_direction_and_lag():
    m = _monthly(n_rows=8, seed=2)
    rev = short_term_reversal(m)

    ret = m.pct_change(1)
    pd.testing.assert_frame_equal(rev, -ret.shift(1))

    # Explicit skip-current-month check: last month has a huge *drop*; the factor
    # at the last row must reflect the prior month's return (-g), not the drop.
    g = 0.02
    n = 6
    dates = pd.date_range("2023-01-31", periods=n, freq="ME")
    prices = [100.0 * (1 + g) ** i for i in range(n)]
    prices[-1] = prices[-2] * 0.5
    m2 = pd.DataFrame({"A": prices}, index=dates)
    rev2 = short_term_reversal(m2)

    expected_last = -g  # -r_{n-2}
    assert np.isclose(rev2.iloc[-1, 0], expected_last, atol=1e-12)
    assert not np.isclose(rev2.iloc[-1, 0], 0.5)  # would be the case if it used the drop


# ---------------------------------------------------------------------------
# Cross-sectional z-score
# ---------------------------------------------------------------------------
def test_zscore_zero_mean_unit_std_per_row():
    df = pd.DataFrame(
        {
            "A": [1, 2, 3],
            "B": [3, 4, 5],
            "C": [5, 6, 7],
        }
    )
    z = zscore_cross_sectional(df)
    assert z.shape == df.shape
    for i in range(len(z)):
        row = z.iloc[i].to_numpy(dtype=float)
        assert np.isclose(row.mean(), 0.0, atol=1e-9)
        assert np.isclose(row.std(ddof=0), 1.0, atol=1e-9)


def test_zscore_with_nan():
    df = pd.DataFrame(
        {
            "A": [1.0, 2.0, 3.0],
            "B": [10.0, np.nan, 30.0],
            "C": [100.0, 200.0, 300.0],
        }
    )
    z = zscore_cross_sectional(df)

    row0 = z.iloc[0].to_numpy(dtype=float)
    assert np.isclose(row0.mean(), 0.0, atol=1e-9)
    assert np.isclose(row0.std(ddof=0), 1.0, atol=1e-9)

    row1 = z.iloc[1]
    assert np.isnan(row1["B"])
    assert not np.isnan(row1["A"]) and not np.isnan(row1["C"])


def test_zscore_degenerate_row_returns_zero():
    df = pd.DataFrame(
        {"A": [5.0, 5.0], "B": [5.0, 5.0], "C": [5.0, 5.0]}
    )
    z = zscore_cross_sectional(df)
    assert (z == 0.0).all().all()


def test_zscore_too_few_valid_gives_nan():
    df = pd.DataFrame(
        {
            "A": [1.0, np.nan],
            "B": [np.nan, np.nan],
            "C": [np.nan, np.nan],
        }
    )
    z = zscore_cross_sectional(df)
    assert z.iloc[0].isna().all()


# ---------------------------------------------------------------------------
# Missing values are handled gracefully across the pipeline
# ---------------------------------------------------------------------------
def test_missing_values_handled():
    df = pd.DataFrame(
        {
            "A": [100.0, 110.0, 121.0, 133.1, 146.41, np.nan, 177.1561],
            "B": [100.0, np.nan, 104.04, 106.1208, 108.2432, 110.4081, 112.6162],
        },
        index=pd.date_range("2024-01-31", periods=7, freq="ME"),
    )

    mom = momentum_12_1(df)
    lv = low_vol(df)
    rev = short_term_reversal(df)
    z = zscore_cross_sectional(rev)

    # With only 7 months there is no 12-month history: momentum is entirely NaN
    # (correct, no lookahead) but the pipeline does not crash.
    assert mom.isna().all().all()
    assert lv.isna().all().all()  # needs 12 monthly returns -> not available here

    # Reversal only needs 2 months, so it yields finite values (missing data handled).
    rev_finite = rev.dropna(axis=1, how="all")
    assert rev_finite.shape[1] > 0
    assert (~rev.iloc[1:].isna()).any().any()

    # A NaN price propagates to that ticker's reversal cell.
    assert np.isnan(rev.loc[rev.index[1], "B"])

    # z-score still yields finite values on rows where at least one name is valid.
    some = z.dropna(axis=1, how="all")
    assert some.shape[1] > 0
