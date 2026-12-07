#!/usr/bin/env bash
# Smoke test for a deployed 9Router + the 9router.sh CLI.
# Runs against a live instance (local Docker, VPS or Railway).
#
#   NINE_ROUTER_URL=https://xxx.up.railway.app \
#   NINE_ROUTER_PASSWORD=... ./tests/smoke.sh
set -uo pipefail

: "${NINE_ROUTER_URL:?set NINE_ROUTER_URL}"
: "${NINE_ROUTER_PASSWORD:?set NINE_ROUTER_PASSWORD}"

HERE="$(cd "$(dirname "$0")/.." && pwd)"
CLI="$HERE/scripts/9router.sh"
export NINE_ROUTER_URL NINE_ROUTER_PASSWORD
NINE_ROUTER_STATE_DIR="$(mktemp -d)"
export NINE_ROUTER_STATE_DIR
trap 'rm -rf "$NINE_ROUTER_STATE_DIR"' EXIT

pass=0; fail=0
ok()  { pass=$((pass + 1)); printf 'PASS  %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL  %s\n' "$1"; [ $# -gt 1 ] && printf '      %s\n' "$2"; }

check_status() { # name expected-code url [auth]
  local name="$1" want="$2" url="$3" auth="${4:-}"
  local code
  if [ -n "$auth" ]; then
    code="$(curl -sS --max-time 30 -o /dev/null -w '%{http_code}' -H "authorization: Bearer $auth" "$url")"
  else
    code="$(curl -sS --max-time 30 -o /dev/null -w '%{http_code}' "$url")"
  fi
  if [ "$code" = "$want" ]; then ok "$name ($code)"; else bad "$name" "expected $want, got $code"; fi
}

check_status "health endpoint" 200 "$NINE_ROUTER_URL/api/health"

if "$CLI" login >/dev/null 2>&1; then ok "login"; else bad "login" "check NINE_ROUTER_PASSWORD"; fi

KEY="$("$CLI" key smoke 2>/dev/null | head -1)"
case "$KEY" in
  sk-*) ok "api key created (${KEY:0:8}...)" ;;
  *) bad "api key created" "got: ${KEY:-<empty>}" ;;
esac

if "$CLI" add-free-models >/dev/null 2>&1; then ok "add-free-models"; else bad "add-free-models"; fi
if "$CLI" add-free-models >/dev/null 2>&1; then ok "add-free-models is idempotent"; else bad "add-free-models is idempotent"; fi

MODELS="$(NINE_ROUTER_KEY="$KEY" "$CLI" models --all 2>/dev/null)"
for m in oc/deepseek-v4.1-flash-free oc/big-pickle; do
  case "$MODELS" in
    *"$m"*) ok "listed: $m" ;;
    *) bad "listed: $m" ;;
  esac
done

# Aliases are call targets, not entries in /v1/models; assert on their own endpoint.
ALIASES="$(curl -sS --max-time 30 -b "$NINE_ROUTER_STATE_DIR/cookies.txt" "$NINE_ROUTER_URL/api/models/alias")"
case "$ALIASES" in
  *free-deepseek*) ok "alias free-deepseek registered" ;;
  *) bad "alias free-deepseek registered" ;;
esac

OUT="$(NINE_ROUTER_KEY="$KEY" "$CLI" test free-deepseek 2>&1)"
case "$OUT" in
  OK*) ok "free completion via alias" ;;
  *FreeUsageLimitError*|*429*)
       printf 'SKIP  free completion (IP hit the upstream free limit)\n' ;;
  *) bad "free completion via alias" "$(printf '%s' "$OUT" | head -1)" ;;
esac

OUT="$(NINE_ROUTER_KEY="$KEY" "$CLI" test oc/glm-5.3-flash 2>&1)"
case "$OUT" in
  FAILED*401*|FAILED*429*) ok "paid model rejected without Zen key (expected)" ;;
  OK*) ok "paid model answered (a Zen key is configured)" ;;
  *) bad "paid model path" "$(printf '%s' "$OUT" | head -1)" ;;
esac

CODE="$(curl -sS --max-time 30 -o /dev/null -w '%{http_code}' -X POST "$NINE_ROUTER_URL/v1/chat/completions" \
  -H 'content-type: application/json' \
  -d '{"model":"free-deepseek","messages":[{"role":"user","content":"hi"}]}')"
if [ "$CODE" = "401" ]; then ok "completion without a key is refused (401)"; else bad "completion without a key is refused" "got $CODE"; fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
