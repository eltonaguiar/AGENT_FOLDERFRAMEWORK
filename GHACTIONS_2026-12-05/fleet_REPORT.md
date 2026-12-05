# GitHub Actions Fleet Health Audit — 2026-12-05

Repos audited: **99** | Workflows classified: **939**

| Bucket | Count |
|---|---|
| BROKEN | 251 |
| RECOVERED | 176 |
| STALE | 16 |
| UNVERIFIED | 5 |
| QUEUE HOG | 4 |
| OK | 5 |
| unknown | 482 |

GitHub Pages enabled: **28** repos

## Repos with BROKEN workflows (need attention)

### findtorontoevents_antigravity_mirror — 123 broken
Active (still firing):
- `.github/workflows/cross-db-audit.yml`
- `.github/workflows/db-sync-to-mirror.yml`
- `.github/workflows/decile-separation-test.yml`
- `.github/workflows/fetch-movies.yml`
- `.github/workflows/incubator-pipeline.yml`
- `.github/workflows/kimi-fetch-movies.yml`
- `.github/workflows/money-ready-snapshot.yml`
- `.github/workflows/quant-auditor-deep-nightly.yml`
- `.github/workflows/research-orchestrator.yml`
- `.github/workflows/spy-data-refresh.yml`
- `.github/workflows/verified-pilot-daily.yml`
Disabled (historical failures): 112 workflows
### findtorontoevents_antigravity.ca — 116 broken
Active (still firing):
- `.github/workflows/actions-failure-guardian.yml`
- `.github/workflows/alpha-engine-fast.yml`
- `.github/workflows/alpha-engine-live.yml`
- `.github/workflows/alpha-gainer-capture.yml`
- `.github/workflows/alpha-verify-predictions.yml`
- `.github/workflows/analyst-tracker.yml`
- `.github/workflows/asterdex-paper-trading.yml`
- `.github/workflows/audit-dashboard.yml`
- `.github/workflows/audit-hourly-update.yml`
- `.github/workflows/automated-reporting.yml`
- `.github/workflows/autonomous_trading.yml`
- `.github/workflows/baby-strat-forward-paper.yml`
- … +104 more
### findtorontoevents.ca — 8 broken
Active (still firing):
- `.github/workflows/send-event-notifications.yml`
- `.github/workflows/send-goal-followups.yml`
Disabled (historical failures): 6 workflows
### TORONTOEVENTS_ANTIGRAVITY — 1 broken
Active (still firing):
- `.github/workflows/ci.yml`
### ServiceNow_Learning — 1 broken
Active (still firing):
- `.github/workflows/pages.yml`
### GTA5TORONTOTRACKER — 1 broken
Active (still firing):
- `<workflow 1>`
### E-findtorontoevents_antigravity.ca---Copy — 1 broken
Active (still firing):
- `<workflow 1>`

## Repos with STALE workflows
- findtorontoevents_antigravity.ca: 9
- TORONTOEVENTS_ANTIGRAVITY: 1
- findtorontoevents_antigravity.ca_copy: 1
- ServiceNow_Learning: 1
- ServiceNow_ServiceGraph_Lab: 1
- AGLINUXPATCH: 1
- ServiceNow_Learning_SAM: 1
- TorontoEvents: 1

## Queue hogs
- ServiceNow-Remote-Table `.github/workflows/pages.yml`: cancel churn 12/20 (60%); no run since 2026-11-04 (31d stale)
- findtorontoevents_antigravity_mirror `.github/workflows/meme-scanner.yml`: cancel churn 4/5 (80%); workflow disabled_manually (intentional decision)
- findtorontoevents_antigravity_mirror `.github/workflows/secret-scan.yml`: cancel churn 1/1 (100%); workflow disabled_manually (intentional decision)
- findtorontoevents_antigravity.ca `.github/workflows/discord-bot.yml`: hog: cancel churn 55% (>50%)

## GitHub Pages inventory

- 2XKOFRAMEDATA → https://eltonaguiar.github.io/2XKOFRAMEDATA/ (branch main)
- ALT_PARALLELSWARM_SAM → https://eltonaguiar.github.io/ALT_PARALLELSWARM_SAM/ (branch main)
- BESTIEJOB → https://eltonaguiar.github.io/BESTIEJOB/ (branch main)
- BOOTFIXPREMIUM_CURSOR → https://eltonaguiar.github.io/BOOTFIXPREMIUM_CURSOR/ (branch main)
- BOOTFIXPREMIUM_GITHUB → https://eltonaguiar.github.io/BOOTFIXPREMIUM_GITHUB/ (branch main)
- BROKENMERMAIDTEST → https://eltonaguiar.github.io/BROKENMERMAIDTEST/ (branch main)
- CLAWSOFDOOM → https://eltonaguiar.github.io/CLAWSOFDOOM/ (branch main)
- EBOND_ServiceNowSalesforce_RUN → https://eltonaguiar.github.io/EBOND_ServiceNowSalesforce_RUN/ (branch main)
- FAVCREATORS → https://eltonaguiar.github.io/FAVCREATORS/ (branch main)
- MENTALHEALTHRESOURCES → https://eltonaguiar.github.io/MENTALHEALTHRESOURCES/ (branch main)
- MOVIESHOWS2_CURSORNOSCROLLINGBUG → https://eltonaguiar.github.io/MOVIESHOWS2_CURSORNOSCROLLINGBUG/ (branch main)
- PORTFOLIO_AND_SCREENCONTROL → https://eltonaguiar.github.io/PORTFOLIO_AND_SCREENCONTROL/ (branch main)
- STOCKSUNIFY → https://eltonaguiar.github.io/STOCKSUNIFY/ (branch main)
- STOCKSUNIFY2 → https://eltonaguiar.github.io/STOCKSUNIFY2/ (branch main)
- ServiceNow-Remote-Table → https://eltonaguiar.github.io/ServiceNow-Remote-Table/ (branch main)
- ServiceNow_Learning → https://eltonaguiar.github.io/ServiceNow_Learning/ (branch main)
- ServiceNow_Learning_SAM → https://eltonaguiar.github.io/ServiceNow_Learning_SAM/ (branch main)
- ServiceNow_Learning_TSOM-_CSM_FSM_SalesCRM_HAM_ITSM → https://eltonaguiar.github.io/ServiceNow_Learning_TSOM-_CSM_FSM_SalesCRM_HAM_ITSM/ (branch main)
- ServiceNow_ServiceGraph_Lab → https://eltonaguiar.github.io/ServiceNow_ServiceGraph_Lab/ (branch main)
- TORONTOEVENTSREVAMP → https://eltonaguiar.github.io/TORONTOEVENTSREVAMP/ (branch main)
- TORONTOEVENTS_ANTIGRAVITY → https://eltonaguiar.github.io/TORONTOEVENTS_ANTIGRAVITY/ (branch gh-pages)
- TORONTOEVENTS_WINDSURF → https://eltonaguiar.github.io/TORONTOEVENTS_WINDSURF/ (branch master)
- ZZZMOVIESHOWS_LEGACY_BROKENPAGE → https://eltonaguiar.github.io/ZZZMOVIESHOWS_LEGACY_BROKENPAGE/ (branch main)
- ZZZ_M0VIESHOWS2_CURSOR → https://eltonaguiar.github.io/ZZZ_M0VIESHOWS2_CURSOR/ (branch main)
- ZZZ_M0VIESHOWS3_ZED_SCROLLSOFFSCREEN → https://eltonaguiar.github.io/ZZZ_M0VIESHOWS3_ZED_SCROLLSOFFSCREEN/ (branch main)
- antigravity_review_Nov192026 → https://eltonaguiar.github.io/antigravity_review_Nov192026/ (branch main)
- findtorontoevents.ca → https://eltonaguiar.github.io/findtorontoevents.ca/ (branch main)
- findtorontoevents_antigravity.ca → https://eltonaguiar.github.io/findtorontoevents_antigravity.ca/ (branch gh-pages)