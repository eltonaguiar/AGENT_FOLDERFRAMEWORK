#!/usr/bin/env bash
# Focused test battery for the bash COMS client hardening (PR #24 / c062936).
#
# Verifies the two defects KODA-TRADER flagged in their patch request are
# resolved on main:
#   1. MQTT_AUTH is a bash ARRAY -- no word-split/glob on creds
#      (previously the single string "$MQTT_AUTH" was word-split/globbed
#       before mosquitto saw it; demo "p a s s*" arrived as multiple args).
#   2. The false "no CLI secrets" doc claim is corrected to an honest
#      argv-exposure note, and the plaintext-credential guard trips under
#      COMS_USER/PASS without COMS_TLS.
set -u

src="${1:-coms}"
if [[ ! -f "$src" ]]; then
  echo "usage: $0 <path-to-coms>" >&2; exit 2
fi

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
stripped="$tmp/coms_stripped"
# Remove only the trailing dispatcher line (`main "$@"`) so sourcing defines the
# functions and runs the top-level config/guard without dispatching a command.
sed '/^main "\$@"/d' "$src" > "$stripped"

pass=0; fail=0
ok(){  echo "  PASS  $1"; pass=$((pass+1)); }
bad(){  echo "  FAIL  $1"; fail=$((fail+1)); }

# ---------- A. plaintext guard trips ----------
echo "== A. plaintext-credential guard"
err="$tmp/errA"
if ( export COMS_USER=joe; unset COMS_TLS COMS_PASS; bash "$stripped" ) 2>"$err"; then
  bad "A: guard did not trip with COMS_USER but no COMS_TLS"
elif [[ $? = 2 ]] && grep -q "refusing to send credentials in plaintext" "$err"; then
  ok "A: guard trips (exit 2) with the expected message"
else
  bad "A: guard tripped but wrong signal (exit=$?)"
fi

# ---------- B/C. MQTT_AUTH array shape + content ----------
echo "== B/C. MQTT_AUTH is a real array, creds preserved verbatim"
res="$(COMS_USER=joe COMS_PASS='p a s s*' COMS_TLS=1 \
  bash -c 'source "$1"; printf "<n=%s>" "${#MQTT_AUTH[@]}"; printf "[%s]" "${MQTT_AUTH[@]}"' \
  _ "$stripped" 2>/dev/null)"
exp='<n=5>[--tls][--username][joe][--pw][p a s s*]'
if [[ "$res" == "$exp" ]]; then
  ok "B/C: array len=5; --tls/--username/joe/--pw/\"p a s s*\" verbatim; glob not expanded"
else
  bad "B/C: got '$res' (expected '$exp')"
fi

# ---------- D. _tls_enabled truthy gating ----------
echo "== D. _tls_enabled truthy gating"
truthy=(1 true TRUE yes YES on ON)
falsy=(0 false FALSE no NO off '' xyz)
for v in "${truthy[@]}"; do
  if COMS_TLS="$v" bash -c 'source "$1"; _tls_enabled' _ "$stripped" 2>/dev/null; then
    ok "D: truthy '$v' -> TLS enabled"
  else
    bad "D: truthy '$v' expected enabled"
  fi
done
for v in "${falsy[@]}"; do
  if COMS_TLS="$v" bash -c 'source "$1"; ! _tls_enabled' _ "$stripped" 2>/dev/null; then
    ok "D: falsy '$v' -> TLS disabled"
  else
    bad "D: falsy '$v' expected disabled"
  fi
done

# ---------- E. static: every mosquitto call uses array form ----------
echo "== E. call-site scan: all mosquitto invocations use \"\${MQTT_AUTH[@]}\""
leftover="$(
  grep -nE 'mosquitto_(pub|sub)' "$src" \
  | grep -vE ':\s*#' \
  | grep -vE ':\s*(echo|printf|date)[[:space:]]' \
  | grep -vE '\$\{MQTT_AUTH\[@\]\}' || true
)"
if [[ -z "$leftover" ]]; then
  ok "E: 0 call sites still use the old unquoted string form"
else
  bad "E: call sites may lack array form:"; printf '%s\n' "$leftover"
fi

echo
echo "RESULT: $pass passed, $fail failed"
[[ $fail = 0 ]]
