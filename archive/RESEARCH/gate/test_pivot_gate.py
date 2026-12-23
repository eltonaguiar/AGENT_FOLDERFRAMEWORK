"""pytest suite for pivot_gate statistical gate module."""

import math

import numpy as np
import pandas as pd
import pytest

import pivot_gate as g

# ---------------------------------------------------------------------------
# Helpers for tiny synthetic data
# ---------------------------------------------------------------------------
def monthly_index(n=72, start="2016-01-01"):
    return pd.date_range(start=start, periods=n, freq="MS")


def monthly_returns(n=72, rng=None, mean=0.01, vol=0.04):
    rng = rng or np.random.default_rng(0)
    return pd.Series(rng.normal(mean, vol, n), index=monthly_index(n))


# ---------------------------------------------------------------------------
# walk_forward_split
# ---------------------------------------------------------------------------
def test_walk_forward_split_disjoint_and_expanding():
    r = monthly_returns(60)
    splits = g.walk_forward_split(r, n_periods=12, embargo=3)
    assert len(splits) >= 1
    train_start = 0
    for train_idx, test_idx in splits:
        # train always starts at 0 (expanding)
        assert train_idx[0] == 0
        # disjoint, no overlap
        assert not set(train_idx.tolist()) & set(test_idx.tolist())
        # train ends before the embargo gap, test starts after it
        assert train_idx[-1] < test_idx[0] - 3
        # test blocks have exactly n_periods
        assert len(test_idx) == 12
        # train expands over time
        assert train_idx[-1] >= train_start
        train_start = train_idx[-1]


def test_walk_forward_split_respects_embargo():
    r = monthly_returns(36)
    # embargo equal to test length -> gap >= n_periods
    splits = g.walk_forward_split(r, n_periods=6, embargo=6)
    for train_idx, test_idx in splits:
        assert test_idx[0] - train_idx[-1] >= 7  # gap = embargo + 1 row
        assert not set(train_idx.tolist()) & set(test_idx.tolist())


def test_walk_forward_split_no_lookahead():
    r = monthly_returns(48)
    splits = g.walk_forward_split(r, n_periods=8, embargo=2)
    seen = set()
    for train_idx, test_idx in splits:
        for t in test_idx.tolist():
            assert t not in seen
            seen.add(t)


def test_walk_forward_split_empty_when_too_short():
    r = monthly_returns(10)
    assert g.walk_forward_split(r, n_periods=12, embargo=0) == []


# ---------------------------------------------------------------------------
# purge
# ---------------------------------------------------------------------------
def test_purge_drops_rows_after_events():
    idx = monthly_index(24)
    r = pd.Series(1.0, index=idx)
    events = [idx[5], idx[15]]
    horizon = pd.Timedelta(days=45)  # covers ~1.5 months
    out = g.purge(r, events, horizon)
    # rows within horizon after each event should be gone
    for ev in events:
        lo, hi = ev, ev + horizon
        kept = out.loc[(out.index > lo) & (out.index <= hi)]
        assert len(kept) == 0
    # sanity: some rows remain
    assert len(out) < len(r)
    assert len(out) > 0


def test_purge_keeps_rows_before_events():
    idx = monthly_index(24)
    r = pd.Series(1.0, index=idx)
    horizon = pd.Timedelta(days=45)
    out = g.purge(r, [idx[10]], horizon)
    # everything strictly before the event remains
    assert len(out.loc[out.index <= idx[10]]) == 11


def test_purge_returns_copy():
    idx = monthly_index(12)
    r = pd.Series(1.0, index=idx)
    out = g.purge(r, [idx[3]], pd.Timedelta(days=40))
    assert out is not r


# ---------------------------------------------------------------------------
# clustered_tstat
# ---------------------------------------------------------------------------
def test_clustered_tstat_matches_naive_with_singleton_clusters():
    rng = np.random.default_rng(1)
    r = monthly_returns(120, rng=rng)
    t_clust = g.clustered_tstat(r, cluster="month", method="cluster")
    # singleton clusters -> ~ naive t
    t_naive = r.mean() / (r.std(ddof=1) / math.sqrt(len(r)))
    assert math.isclose(t_clust, t_naive, rel_tol=0.15)


def test_clustered_vs_naive_differ_within_cluster_corr():
    # build daily-like data with strong intra-month correlation
    idx = pd.date_range("2020-01-01", periods=300, freq="D")
    rng = np.random.default_rng(2)
    month_effects = rng.normal(0, 0.03, size=len(pd.PeriodIndex(idx, freq="M")))
    month_ids = pd.PeriodIndex(idx, freq="M").asi8 - pd.PeriodIndex(idx, freq="M").asi8.min()
    x = month_effects[month_ids] + rng.normal(0, 0.001, size=len(idx))
    r = pd.Series(x, index=idx)
    t_clust = g.clustered_tstat(r, cluster="month", method="cluster")
    t_naive = r.mean() / (r.std(ddof=1) / math.sqrt(len(r)))
    assert not math.isclose(t_clust, t_naive, rel_tol=0.1)
    # robust SE is larger under positive within-cluster correlation -> |t| smaller
    assert abs(t_clust) < abs(t_naive)


def test_clustered_newey_west_runs():
    r = monthly_returns(100)
    t = g.clustered_tstat(r, method="newey-west")
    assert math.isfinite(t)
    t2 = g.clustered_tstat(r, method="newey-west", newey_west_lags=3)
    assert math.isfinite(t2)


def test_clustered_invalid_method_raises():
    r = monthly_returns(24)
    with pytest.raises(ValueError):
        g.clustered_tstat(r, method="bogus")


# ---------------------------------------------------------------------------
# bonferroni / holm
# ---------------------------------------------------------------------------
def test_bonferroni_thresholds_ge_raw_and_sorted():
    raw = [0.01, 0.04, 0.5]
    adj = g.bonferroni(raw, n_tests=3)
    assert np.all(adj >= raw)
    assert np.all(np.diff(adj) >= -1e-12)  # nondecreasing after sorting


def test_holm_nonmonotonic_products_still_monotonic():
    raw = [0.01, 0.02, 0.03]
    adj = g.holm_bonferroni(raw, n_tests=3)
    assert np.all(np.diff(adj) >= -1e-12)
    # holm adjusted >= raw
    assert np.all(adj >= np.sort(raw))
    # holm <= bonferroni (strictly more powerful)
    bf = g.bonferroni(raw, n_tests=3)
    assert np.all(adj <= bf + 1e-12)


def test_corrections_clip_at_one():
    raw = [0.7, 0.8, 0.9]
    assert np.all(g.bonferroni(raw, 5) == 1.0)
    assert np.all(g.holm_bonferroni(raw, 5) == 1.0)


# ---------------------------------------------------------------------------
# gate_report
# ---------------------------------------------------------------------------
def test_gate_report_keys_and_string():
    r = monthly_returns(60, mean=0.004, vol=0.03)
    config = {"annualization": 12, "min_sharpe": 0.2, "max_drawdown": -0.4}
    report, summary = g.gate_report(r, bench_returns=r * 0.5, config=config)
    expected_keys = {
        "n_periods", "annualization", "total_return", "annualized_return",
        "annualized_vol", "sharpe", "max_drawdown", "t_stat", "t_df",
        "t_p_value", "p_value_method", "checks", "verdict", "report",
    }
    assert expected_keys <= set(summary.keys())
    assert isinstance(report, str)
    assert "VERDICT:" in report
    assert "PASS" in report or "FAIL" in report
    assert isinstance(summary["verdict"], bool)
    assert summary["report"] == report


def test_gate_report_passes_on_strong_strategy():
    rng = np.random.default_rng(3)
    r = pd.Series(rng.normal(0.03, 0.05, 120), index=monthly_index(120))
    config = {"min_sharpe": 0.3, "max_drawdown": -0.5}
    _, summary = g.gate_report(r, config=config)
    assert summary["verdict"] is True


def test_gate_report_fails_on_weak_strategy():
    rng = np.random.default_rng(4)
    r = pd.Series(rng.normal(0.0, 0.02, 60), index=monthly_index(60))
    config = {"min_sharpe": 2.0, "max_drawdown": -0.05}
    _, summary = g.gate_report(r, config=config)
    assert summary["verdict"] is False
