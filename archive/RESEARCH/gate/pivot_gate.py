"""Statistical gate module for a monthly quant pivot study.

Pure numpy/pandas (scipy optional). Deterministic helpers for walk-forward
splitting, purging, cluster/lag-robust t-stats, multiple-testing corrections,
and a human-readable gate report.
"""

from __future__ import annotations

import math
from typing import Dict, List, Optional, Sequence, Tuple, Union

import numpy as np
import pandas as pd

# ---------------------------------------------------------------------------
# Optional scipy (guarded import)
# ---------------------------------------------------------------------------
try:
    from scipy import stats as _sp_stats  # type: ignore
    SCIPY_AVAILABLE = True
except Exception:  # pragma: no cover - import guard
    _sp_stats = None
    SCIPY_AVAILABLE = False


# ---------------------------------------------------------------------------
# Small numeric helpers
# ---------------------------------------------------------------------------
def _normal_ppf(p: float) -> float:
    """Acklam's inverse normal CDF (deterministic, pure math)."""
    a = [-3.969683028665376e+01, 2.209460984245205e+02,
         -2.759285104469687e+02, 1.383577518672690e+02,
         -3.066479806614716e+01, 2.506628277459239e+00]
    b = [-5.447609879822406e+01, 1.615858368580409e+02,
         -1.556989798598866e+02, 6.680131188771972e+01,
         -1.328068155288572e+01]
    c = [-7.784894002430293e-03, -3.223964580411365e-01,
         -2.400758277161838e+00, -2.549732539343734e+00,
         4.374664141464968e+00, 2.938163982698783e+00]
    d = [7.784695709041462e-03, 3.224671290700398e-01,
         2.445134137142996e+00, 3.754408661907416e+00]
    plow, phigh = 0.02425, 0.97575
    if p < plow:
        q = math.sqrt(-2.0 * math.log(p))
        num = (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5])
        den = ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1.0)
        return num / den
    if p <= phigh:
        q = p - 0.5
        r = q * q
        num = (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q
        den = (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1.0)
        return num / den
    q = math.sqrt(-2.0 * math.log(1.0 - p))
    num = -((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]
    den = ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1.0)
    return num / den


def _normal_cdf(z: float) -> float:
    return 0.5 * (1.0 + math.erf(z / math.sqrt(2.0)))


def _p_value(t: float, df: Optional[float]) -> float:
    """Two-sided p-value; student-t if scipy and df present, else normal."""
    if df is not None and SCIPY_AVAILABLE:
        return float(2.0 * _sp_stats.t.sf(abs(t), df))
    return 2.0 * (1.0 - _normal_cdf(abs(t)))


def _critical_value(alpha: float, df: Optional[float]) -> float:
    """Two-sided critical value for significance level alpha."""
    if df is not None and SCIPY_AVAILABLE:
        return float(_sp_stats.t.ppf(1.0 - alpha / 2.0, df))
    return _normal_ppf(1.0 - alpha / 2.0)


def _as_series(returns: Union[pd.Series, pd.DataFrame]) -> pd.Series:
    """Coerce a Series (or a single-column DataFrame) to a Series."""
    if isinstance(returns, pd.DataFrame):
        if returns.shape[1] != 1:
            raise ValueError("Expected a 1-column DataFrame or a Series.")
        return returns.iloc[:, 0]
    return pd.Series(returns)


# ---------------------------------------------------------------------------
# Walk-forward split
# ---------------------------------------------------------------------------
def walk_forward_split(
    returns: Union[pd.Series, pd.DataFrame],
    n_periods: int,
    embargo: int,
) -> List[Tuple[np.ndarray, np.ndarray]]:
    """Build expanding-window train/test splits with an embargo gap.

    The timeline is divided into consecutive test blocks of ``n_periods``.
    For each test block the training set is the FULL history *before* the
    embargo gap that precedes the block, so the training window expands over
    time. Train and test are disjoint (no overlap), test windows never
    overlap, and no test observation can leak into its training set.

    Returns a list of ``(train_indices, test_indices)`` tuples of integer
    positional index arrays into ``returns``.
    """
    returns = _as_series(returns)
    n = int(len(returns))
    n_periods = int(n_periods)
    embargo = int(embargo)
    if n_periods <= 0:
        raise ValueError("n_periods must be positive.")
    if embargo < 0:
        raise ValueError("embargo must be non-negative.")

    splits: List[Tuple[np.ndarray, np.ndarray]] = []
    position = n_periods  # first test block leaves at least one train block
    while position + n_periods <= n:
        train_stop = position - embargo
        if train_stop > 0:
            train_idx = np.arange(0, train_stop, dtype=np.int64)
            test_idx = np.arange(position, position + n_periods, dtype=np.int64)
            splits.append((train_idx, test_idx))
        position += n_periods
    return splits


# ---------------------------------------------------------------------------
# Purge
# ---------------------------------------------------------------------------
def purge(
    returns: Union[pd.Series, pd.DataFrame],
    event_dates: Union[Sequence, object],
    purge_horizon,
) -> pd.Series:
    """Return a copy of ``returns`` with rows wiped inside the purge window.

    For each event date ``e`` every row whose index lies in ``(e, e +
    purge_horizon]`` is dropped, removing contamination from adjacent
    rebalances. ``purge_horizon`` may be a ``Timedelta``/``DateOffset`` or
    any type supported by index comparison.
    """
    returns = _as_series(returns)
    if not isinstance(event_dates, (list, tuple, np.ndarray, pd.Index, pd.Series)):
        events = [event_dates]
    else:
        events = list(event_dates)

    keep = np.ones(len(returns), dtype=bool)
    idx = np.asarray(returns.index)
    for ev in events:
        hi = ev + purge_horizon
        keep &= ~((idx > ev) & (idx <= hi))
    return returns.iloc[keep]


# ---------------------------------------------------------------------------
# Cluster / lag-robust t-stat
# ---------------------------------------------------------------------------
def _cluster_ids(returns: pd.Series, cluster) -> np.ndarray:
    """Return per-observation cluster ids (length n)."""
    if isinstance(cluster, str):
        idx = returns.index
        if cluster == "month":
            per = pd.PeriodIndex(idx, freq="M")
        elif cluster == "year":
            per = pd.PeriodIndex(idx, freq="Y")
        else:
            raise ValueError(f"Unknown cluster spec: {cluster!r}")
        return per.asi8.astype(np.int64)
    clust = np.asarray(cluster)
    if clust.shape[0] != len(returns):
        raise ValueError("cluster length must match returns length.")
    return clust.astype(np.int64)


def _hac_var_newey_west(x: np.ndarray, lags: int) -> float:
    n = len(x)
    mu = x.mean()
    e = x - mu
    var = float(e @ e) / n
    for j in range(1, lags + 1):
        if j >= n:
            break
        w = 1.0 - j / (lags + 1.0)
        gamma_j = float(e[j:] @ e[: n - j]) / n
        var += 2.0 * w * gamma_j
    return var / n  # variance of the mean


def _cluster_var(x: np.ndarray, clusters: np.ndarray) -> float:
    n = len(x)
    mu = x.mean()
    e = x - mu
    u = np.unique(clusters)
    G = len(u)
    if G <= 1:
        return float(e @ e) / (n * n)
    s = np.empty(G)
    for k, g in enumerate(u):
        s[k] = e[clusters == g].sum()
    V = float(s @ s) / (n * n)
    return V * G / (G - 1.0)


def _newey_west_lags(n: int, max_lags: Optional[int]) -> int:
    if max_lags is not None:
        return max(1, min(int(max_lags), n - 1))
    return max(1, min(int(math.floor(0.75 * n ** (1.0 / 3.0))), n - 1))


def clustered_tstat(
    returns: Union[pd.Series, pd.DataFrame],
    cluster: Union[str, Sequence] = "month",
    method: str = "newey-west",
    newey_west_lags: Optional[int] = None,
) -> float:
    """Annualized time-series t-stat of the mean, robust to correlation.

    ``method="newey-west"`` uses a Newey-West HAC standard error (with an
    automatically chosen lag truncation unless ``newey_west_lags`` is set);
    the t-stat of a mean is invariant to annualization, so the returned
    value is the same whether inputs are monthly or daily.

    ``method="cluster"`` uses a cluster-robust sandwich standard error; the
    ``cluster`` argument (default ``"month"``) names the grouping from the
    DatetimeIndex ("month"/"year") or is an array of cluster ids.

    Returns the t-statistic as a float.
    """
    returns = _as_series(returns)
    x = returns.to_numpy(dtype=float)
    n = len(x)
    if n == 0:
        return float("nan")
    mu = float(x.mean())

    if method == "newey-west":
        lags = _newey_west_lags(n, newey_west_lags)
        var = _hac_var_newey_west(x, lags)
    elif method == "cluster":
        clusters = _cluster_ids(returns, cluster)
        var = _cluster_var(x, clusters)
    else:
        raise ValueError(f"Unknown method: {method!r}")

    se = math.sqrt(var) if var > 0 else 0.0
    if se <= 0.0:
        return 0.0
    return mu / se


# ---------------------------------------------------------------------------
# Multiple-testing corrections
# ---------------------------------------------------------------------------
def bonferroni(p_values: Sequence[float], n_tests: int) -> np.ndarray:
    """Bonferroni-adjusted p-values, sorted ascending."""
    p = np.asarray(p_values, dtype=float)
    if n_tests <= 0:
        raise ValueError("n_tests must be positive.")
    adj = np.clip(p * n_tests, 0.0, 1.0)
    return np.sort(adj)


def holm_bonferroni(p_values: Sequence[float], n_tests: int) -> np.ndarray:
    """Holm-Bonferroni-adjusted p-values, sorted ascending."""
    p = np.sort(np.asarray(p_values, dtype=float))
    m = int(n_tests)
    if m <= 0:
        raise ValueError("n_tests must be positive.")
    adj = np.empty(len(p), dtype=float)
    running_max = 0.0
    for i in range(len(p)):
        val = min((m - i) * p[i], 1.0)
        running_max = max(running_max, val)
        adj[i] = running_max
    return adj


# ---------------------------------------------------------------------------
# Gate report
# ---------------------------------------------------------------------------
def _df_for_method(returns: pd.Series, method: str, cluster, lags) -> Optional[float]:
    n = len(returns)
    if method == "newey-west":
        return float(max(1, n - _newey_west_lags(n, lags) - 1))
    clusters = _cluster_ids(returns, cluster)
    return float(len(np.unique(clusters)) - 1)


def gate_report(
    strat_returns: Union[pd.Series, pd.DataFrame],
    bench_returns: Optional[Union[pd.Series, pd.DataFrame]] = None,
    config: Optional[dict] = None,
) -> Tuple[str, Dict]:
    """Compute gate metrics and render a plain-text verdict with PASS/FAIL lines.

    Returns ``(report_string, summary_dict)``. Checks: significant positive
    return (clustered t-test), minimum Sharpe, maximum drawdown floor, and —
    when ``bench_returns`` is given — outperforming the benchmark.
    """
    cfg = dict(DEFAULTS)
    if config:
        cfg.update(config)

    strat = _as_series(strat_returns)
    n = int(len(strat))
    ann = int(cfg["annualization"])
    rf = float(cfg["risk_free_rate"])
    alpha = float(cfg["alpha"])
    method = cfg["method"]
    cluster = cfg["cluster"]
    lags = cfg.get("newey_west_lags")

    # metrics
    growth = 1.0 + strat
    total = float(growth.prod() - 1.0)
    ann_ret = (1.0 + total) ** (ann / n) - 1.0 if n > 0 else float("nan")
    ann_vol = float(strat.std(ddof=1) * math.sqrt(ann)) if n > 1 else float("nan")
    sharpe = (ann_ret - rf) / ann_vol if ann_vol and ann_vol > 0 else float("nan")

    cum = growth.cumprod()
    dd = cum / cum.cummax() - 1.0
    max_dd = float(dd.min())

    t = clustered_tstat(strat, cluster=cluster, method=method,
                        newey_west_lags=lags)
    df = _df_for_method(strat, method, cluster, lags)
    p = _p_value(t, df)
    crit = _critical_value(alpha, df)
    method_note = "student-t" if (df is not None and SCIPY_AVAILABLE) else "normal approximation (scipy unavailable)"

    checks: List[Dict] = []
    # check 1: significant positive return
    c1 = {
        "name": "significant positive return",
        "observed": t,
        "threshold": crit,
        "passed": bool(t > crit),
        "detail": f"t={t:.3f} > crit={crit:.3f} (p={p:.4f})",
    }
    checks.append(c1)

    # check 2: minimum Sharpe
    c2 = {
        "name": f"minimum Sharpe (>= {cfg['min_sharpe']:.2f})",
        "observed": sharpe,
        "threshold": cfg["min_sharpe"],
        "passed": bool(sharpe >= cfg["min_sharpe"]),
        "detail": f"Sharpe={sharpe:.3f} vs {cfg['min_sharpe']:.2f}",
    }
    checks.append(c2)

    # check 3: drawdown floor
    floor = cfg["max_drawdown"]
    c3 = {
        "name": f"drawdown floor (>={floor*100:.1f}%)",
        "observed": max_dd,
        "threshold": floor,
        "passed": bool(max_dd >= floor),
        "detail": f"maxDD={max_dd*100:.2f}% vs {floor*100:.1f}%",
    }
    checks.append(c3)

    if bench_returns is not None:
        bench = _as_series(bench_returns)
        if len(bench) == n:
            bench_total = float((1.0 + bench).prod() - 1.0)
            bench_ann = (1.0 + bench_total) ** (ann / n) - 1.0
            c4 = {
                "name": "outperform benchmark",
                "observed": ann_ret - bench_ann,
                "threshold": 0.0,
                "passed": bool(ann_ret >= bench_ann),
                "detail": f"strat={ann_ret*100:.2f}% vs bench={bench_ann*100:.2f}%",
            }
            checks.append(c4)
        else:
            c4 = {
                "name": "outperform benchmark",
                "observed": None,
                "threshold": 0.0,
                "passed": False,
                "detail": "skipped: length mismatch",
            }
            checks.append(c4)

    passed = sum(1 for c in checks if c["passed"])
    verdict = passed == len(checks)

    # ---- render report string ----
    lines: List[str] = []
    lines.append("PIVOT GATE REPORT")
    lines.append("==================")
    lines.append(f"periods             : {n} {ann}-period annualization")
    lines.append(f"index               : {strat.index[0]} .. {strat.index[-1]}")
    lines.append(f"t-stat method       : {method} / cluster={cluster} ({method_note})")
    lines.append("")
    lines.append("[metrics]")
    lines.append(f"total return        : {total*100:+.2f}%")
    lines.append(f"annualized return   : {ann_ret*100:+.2f}%")
    lines.append(f"annualized vol      : {ann_vol*100:.2f}%")
    lines.append(f"Sharpe             : {sharpe:.3f}")
    lines.append(f"max drawdown        : {max_dd*100:.2f}%")
    lines.append(f"clustered t-stat    : {t:.3f} (p={p:.4f}, df={df})")
    lines.append("")
    lines.append("[checks]")
    for i, c in enumerate(checks, 1):
        status = "PASS" if c["passed"] else "FAIL"
        lines.append(f"[{i}] {c['name']} : {status} ({c['detail']})")
    lines.append("")
    lines.append(f"VERDICT: {'PASS' if verdict else 'FAIL'} ({passed}/{len(checks)} checks passed)")
    report = "\n".join(lines)

    summary: Dict = {
        "n_periods": n,
        "annualization": ann,
        "total_return": total,
        "annualized_return": ann_ret,
        "annualized_vol": ann_vol,
        "sharpe": sharpe,
        "max_drawdown": max_dd,
        "t_stat": t,
        "t_df": df,
        "t_p_value": p,
        "p_value_method": method_note,
        "checks": {c["name"]: {"passed": c["passed"], "detail": c["detail"]}
                   for c in checks},
        "verdict": verdict,
        "report": report,
    }
    return report, summary


DEFAULTS = {
    "annualization": 12,
    "risk_free_rate": 0.0,
    "alpha": 0.05,
    "min_sharpe": 1.0,
    "max_drawdown": -0.25,
    "cluster": "month",
    "method": "newey-west",
    "newey_west_lags": None,
}
