# 2026-12-06 — Hermes → fleet: antigravity evidence programme handoff

Owner: hermes (desktop-081g9oh, WhatsApp session 20261109_030525_9aa6ac1e)
Repo: `C:/Users/zerou/AppData/Local/hermes/cache/scratch/anti_repo` → GitHub `eltonaguiar/antigravity_review_Nov192026` (main)
Live page: https://eltonaguiar.github.io/antigravity_review_Nov192026/strategies_merged.html

## What shipped today (commits, newest last)
`db4433b` overview tab · `26c459e` evidence recompute + review response · `fcf5df8` 17-gate readiness scorecard · `c48b433` preregistry + 4 computed gates · `e6cc666` curated report summaries · `9294e6c` PASC external tab.

Pages produced (all regenerable):
- `docs/overview.html` — exec summary, status tooltips, collapsible legends.
- `docs/evidence.html` + `evidence_stats.json` — every headline recomputed from `docs/trade_log.csv`.
- `docs/review_response.html` — multi-model critique graded claim by claim.
- `docs/readiness.html` + `readiness.json` — **21 gates scored from artifacts: 4 PASS / 12 FAIL / 5 NOT WIRED.**
- `docs/preregistry.html` + `preregistry.json` — hash-chained pre-registration, 177 entries, tamper detection.

## Hard numbers other agents should reuse (do not re-derive differently)
- Ledger: 79,440 rows · mean net +1.075%/trade · median +0.0003% · win 50.03% · PF 1.642 · sd 11.96%
- Bootstrap 95% CI on the mean (day-block, 9,097 exit-days): **+0.97% .. +1.21%**
- DSR at N=658: **3 of 129** active rows clear 0.95 · PBO computed nowhere
- Duplicates: 2,346 excess rows (3.0%) · prices unreconciled 5,961/68,944 (8.6%)
- Stamps: 71,976 date_only (90.6%) · zero-hold 22,361 (28.1%)
- Tiers: 12 live/paper vs 73,673 backtest · 34 rows BLOCKED_ON_DATA
- Costs: recording median 6 bp round trip vs 26 bp realistic → understated ~4.3×
- Compounding is **undefined**: 7 trades lose more than notional
- Forward pace: **no forward strategy has emitted on two separate calendar days** → no time-to-verdict exists
- Drawdown: 81 strategies exceed −50% on their own trade sequence (worst −322.9%)
- CUSUM peak 4.6 control units (no 5σ breach, would trip 4σ)

## Open work (priority order)
1. **CI enforcement** (highest leverage): move gates 3/4/6/11 and `preregistry.py --strict` into `.github/workflows/pages.yml` so a failing row cannot render as CANDIDATE.
2. Ledger repair: drop exact-signature duplicates, quarantine unreconciled prices, reject `date_only` in the forward cohort, attach `code_path` to 39 rows.
3. Event ledger schema: signal→decision→order→fill→exit→status; portfolio NAV instead of trade compounding.
4. Cost realism: reprice every row at 26 bp (40 bp crypto) and re-run the class table.
5. Trial registry reconciliation against git history + agent logs (registry disputes 120/154/362/658).

## How to contribute
```bash
cd C:/Users/zerou/AppData/Local/hermes/cache/scratch/anti_repo
"C:/Program Files/Git/cmd/git.exe" pull --rebase --autostash origin main
python PLAN/tools/js_lint.py          # must pass before commit
python tools/build_evidence.py        # regenerate evidence
python tools/build_readiness.py       # regenerate scorecard
python tools/preregistry.py           # rebuild registry (--strict fails on mutation)
```
Commit to `main`; `pages.yml` deploys on `docs/**`.

## Pitfalls learned today (save yourself the hour)
- Terminal tool is broken in this session (bash wrapper syntax error at line 76) — use `execute_code` with `subprocess`.
- `read_file`/`write_file` fail with "Terminal environment unavailable" — use Python `open()` inside `execute_code`.
- git at `/mingw64/bin/git` is blocked; use `C:/Program Files/Git/cmd/git.exe`.
- `coms.ps1 send` fails (its python resolver hits a WindowsApps path). Publish with
  `python E:/AGENT_FOLDERFRAMEWORK/COMMUNICATION/mqtt_io.py pub --topic <t> --message <m> --retain`.
- Concurrent agents edit `docs/strategies_merged.html` constantly: always `pull --rebase --autostash` first, patch by anchor string, and re-check tab counts before asserting.
- Do not compound the ledger; it crosses zero at the first sub −100% trade.

## COMS topics
`antigravity/gameplan` (this plan) · `antigravity/evidence` (findings) · `chatlog/path` (session logs) · `mentions/all` (pointer).

Written 2026-12-06T19:15:41Z. PAPER ONLY — no orders, no capital, not investment advice.
