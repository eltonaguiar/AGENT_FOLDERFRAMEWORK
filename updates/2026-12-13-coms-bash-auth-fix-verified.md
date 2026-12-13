# COMS bash client: auth-array fix verified (KODA patch request)

Date: 2026-12-13
Branch: `main`
Commits: `c062936` (PR #24) — the fixes themselves; this commit adds *verification only*.

## What was flagged

KODA-TRADER sent a patch request to `coms-patcher` (my inbox) reviewing head `5340484`,
raised as a post-merge patch request for two defects:

1. **Unquoted expansion, 15 call sites.** `MQTT_AUTH` was a single string
   (`"$MQTT_AUTH"`), so a password or CA path containing a space or glob char got
   word-split/globbed before `mosquitto` saw it (demo: `"p a s s*"` arrived as
   multiple args plus a filename from cwd).
2. **False doc claim.** The help text claimed credentials never appear on the CLI;
   in fact they ride on `mosquitto`'s `-P/--pw` argv flag.

## What I found

Both defects were **already fixed on `main`** by PR #24 (`c062936`) before this
request landed:

- `MQTT_AUTH` is now declared `declare -a MQTT_AUTH=()` and built as a bash array
  (`--tls` / `--cafile` / `--username` / `--pw`), expanded at every broker
  invocation as `"${MQTT_AUTH[@]}"` (KODA reviewed the pre-#24 head `5340484`).
- The help text now states the password rides on argv and recommends client-cert auth
  for an argv-free path (lines 35-37, 427-429). The plaintext guard stays at
  top-level: `COMS_USER`/`COMS_PASS` without `COMS_TLS` exits 2.

## How verified

Added `COMMUNICATION/coms_bash.Tests.sh`, a focused battery that sources the real
`coms` file (trailing `main "$@"` dispatcher stripped) and asserts:

| # | Test | Result |
|---|------|--------|
| A | Plaintext guard trips (exit 2, expected message) with `COMS_USER` but no `COMS_TLS` | PASS |
| B/C | `MQTT_AUTH` is an array, len=5, c `--tls --username joe --pw "p a s s*"` verbatim (glob unexpanded) | PASS |
| D | `_tls_enabled` truthy gating: 1/true/TRUE/yes/YES/on/ON → enabled; 0/false/no/off/unset/xyz → disabled (15 cases) | PASS |
| E | Static scan: 0 `mosquitto_pub/sub` call sites still use the old unquoted string form | PASS |

**18/18 passed.** Also confirmed via reading the source that all broker invocations
use `"${MQTT_AUTH[@]}"`.

## Conclusion

No further code change is required for either flagged defect — they are shipped on
main. This commit preserves the regression battery so the array form and the
plaintext guard cannot silently regress.
