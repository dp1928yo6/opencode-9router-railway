#!/usr/bin/env bash
# 9router.sh - manage a self-hosted 9Router (Railway, VPS or local Docker)
# from the command line: log in, create API keys, register the free OpenCode
# models, check the gateway and run a test completion.
#
# Requires: curl, jq
# Environment:
#   NINE_ROUTER_URL       base URL of the panel, e.g. https://xxx.up.railway.app
#   NINE_ROUTER_PASSWORD  panel password (INITIAL_PASSWORD on the server)
#   NINE_ROUTER_KEY       optional API key; otherwise read from the state dir
#   NINE_ROUTER_STATE_DIR optional, default ~/.config/9router-cli
set -euo pipefail

BASE="${NINE_ROUTER_URL:-}"
BASE="${BASE%/}"
STATE="${NINE_ROUTER_STATE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/9router-cli}"
JAR="$STATE/cookies.txt"
KEYFILE="$STATE/api-key"
NODEFILE="$STATE/zen-node-id"
# Model ids verified to answer through the free OpenCode lane of 9Router.
FREE_MODELS=(
  "deepseek-v4.1-flash-free|DeepSeek V4.1 Flash Free|free-deepseek"
  "mimo-v2.6-flash-free|MiMo V2.6 Flash Free|free-mimo"
  "big-pickle|Big Pickle|free-big-pickle"
  "iceman-free|Iceman Free|free-iceman"
  "flint-40b-free|Flint 40B Free|free-flint"
  "hy4-flash-free|HY4 Flash Free|free-hy4"
  "nemotron-3.5-lightning-free|Nemotron 3.5 Lightning Free|free-nemotron"
  "nemotron-3.5-super-vl-free|Nemotron 3.5 Super VL Free|free-nemotron-vl"
  "seaglass-alpha-free|Seaglass Alpha Free|free-seaglass"
  "subq-savant-1.4-free|SubQ Savant 1.4 Free|free-subq"
)

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }

need_deps() {
  command -v curl >/dev/null 2>&1 || die "curl is required"
  command -v jq   >/dev/null 2>&1 || die "jq is required (apt install jq / brew install jq)"
}

need_base() {
  [ -n "$BASE" ] || die "set NINE_ROUTER_URL first, e.g.
  export NINE_ROUTER_URL=https://your-9router.up.railway.app"
}

need_cookie() {
  [ -s "$JAR" ] || die "not logged in: run '$0 login' first"
}

need_key() {
  if [ -z "${NINE_ROUTER_KEY:-}" ]; then
    [ -s "$KEYFILE" ] || die "no API key yet: run '$0 key <name>' (or export NINE_ROUTER_KEY)"
    NINE_ROUTER_KEY="$(cat "$KEYFILE")"
  fi
}

# request METHOD PATH [JSON] -> writes body to $BODY_FILE, echoes http status
BODY_FILE="$STATE/.last-body"
mkdir -p "$STATE"
request() {
  local method="$1" path="$2" data="${3:-}"
  : >"$BODY_FILE"
  if [ -n "$data" ]; then
    curl -sS --max-time 60 -o "$BODY_FILE" -w '%{http_code}' \
      -X "$method" "$BASE$path" \
      -c "$JAR" -b "$JAR" \
      -H 'content-type: application/json' \
      --data "$data"
  else
    curl -sS --max-time 60 -o "$BODY_FILE" -w '%{http_code}' \
      -X "$method" "$BASE$path" \
      -c "$JAR" -b "$JAR"
  fi
}

request_api() {
  local method="$1" path="$2" data="${3:-}"
  : >"$BODY_FILE"
  if [ -n "$data" ]; then
    curl -sS --max-time 180 -o "$BODY_FILE" -w '%{http_code}' \
      -X "$method" "$BASE$path" \
      -H "authorization: Bearer $NINE_ROUTER_KEY" \
      -H 'content-type: application/json' \
      --data "$data"
  else
    curl -sS --max-time 60 -o "$BODY_FILE" -w '%{http_code}' \
      -X "$method" "$BASE$path" \
      -H "authorization: Bearer $NINE_ROUTER_KEY"
  fi
}

explain_failure() {
  local body="$1" code="$2"
  local msg err_type
  msg="$(jq -r '.error.message // .error.error.message // .error // empty' <<<"$body" 2>/dev/null || true)"
  err_type="$(jq -r '.error.type // empty' <<<"$body" 2>/dev/null || true)"
  case "$msg$err_type" in
    *FreeUsageLimitError*|*"Free usage limit"*)
      say "  cause: this IP hit the OpenCode free-lane limit."
      say "  fix: wait, use another egress IP, or a paid OpenCode key (see '$0 key-help')." ;;
    *"Missing API key"*|*AuthError*)
      say "  cause: that model is not on the free lane; upstream wants a paid key."
      say "  fix: free ids end in '-free' (plus big-pickle); for glm-5.3-flash use '$0 add-zen'." ;;
    *RegionError*|*"not available in your"*)
      say "  cause: model is region-locked for this server's IP." ;;
    *"Invalid credential"*|*Invalid*key*)
      say "  cause: the upstream credential for that provider is wrong or expired." ;;
  esac
  [ -n "$msg" ] && say "  upstream: $msg (http $code)"
}

cmd_login() {
  need_base
  mkdir -p "$STATE"; chmod 700 "$STATE"
  local pw="${NINE_ROUTER_PASSWORD:-}"
  if [ -z "$pw" ]; then
    printf 'panel password: '
    stty -echo 2>/dev/null || true
    read -r pw
    stty echo 2>/dev/null || true
    printf '\n'
  fi
  [ -n "$pw" ] || die "empty password"
  local code
  code="$(request POST /api/auth/login "$(jq -nc --arg p "$pw" '{password:$p}')")"
  if [ "$code" != "200" ]; then
    say "login failed (http $code): $(jq -r '.error // .' "$BODY_FILE" 2>/dev/null | head -c 300)"
    case "$(cat "$BODY_FILE" 2>/dev/null)" in
      *"Default password"*) say "hint: the server has no INITIAL_PASSWORD set; login from the server's own machine or set INITIAL_PASSWORD and redeploy." ;;
    esac
    return 1
  fi
  chmod 600 "$JAR"
  say "logged in to $BASE"
}

cmd_logout() { rm -f "$JAR"; say "cookie removed"; }

cmd_key() {
  need_base; need_cookie
  local name="${1:-cli-key}"
  local code
  code="$(request POST /api/keys "$(jq -nc --arg n "$name" '{name:$n}')")"
  [ "$code" = "200" ] || [ "$code" = "201" ] || { say "failed (http $code): $(cat "$BODY_FILE")"; return 1; }
  local key
  key="$(jq -r '.key // .apiKey // empty' "$BODY_FILE")"
  [ -n "$key" ] || { say "no key in response: $(cat "$BODY_FILE")"; return 1; }
  mkdir -p "$STATE"; printf '%s' "$key" >"$KEYFILE"; chmod 600 "$KEYFILE"
  say "$key"
  say "" >&2
  say "saved to $KEYFILE" >&2
}

cmd_keys() {
  need_base; need_cookie
  local code; code="$(request GET /api/keys)"
  [ "$code" = "200" ] || { say "failed (http $code). are you logged in?"; return 1; }
  jq -r '(.keys // .data // .)[] | "\(.name)\t\(.id // "-")\t\(.createdAt // "-")"' "$BODY_FILE" 2>/dev/null \
    || cat "$BODY_FILE"
}

cmd_models() {
  need_base; need_key
  local code; code="$(request_api GET /v1/models)"
  [ "$code" = "200" ] || { say "failed (http $code): $(cat "$BODY_FILE" | head -c 300)"; return 1; }
  if [ "${1:-}" = "--all" ]; then
    jq -r '.data[].id' "$BODY_FILE" | sort
  else
    local oc; oc="$(jq -r '.data[].id' "$BODY_FILE" | grep '^oc/' | sort || true)"
    if [ -n "$oc" ]; then printf '%s\n' "$oc"; else say "no oc/* models yet; run '$0 add-free-models'"; fi
    say "" >&2
    say "(only oc/* shown; '$0 models --all' prints every provider's models)" >&2
  fi
}

cmd_add_free_models() {
  need_base; need_cookie
  local added=0 alias_added=0 entry id name alias code
  for entry in "${FREE_MODELS[@]}"; do
    IFS='|' read -r id name alias <<<"$entry"
    code="$(request POST /api/models/custom \
      "$(jq -nc --arg i "$id" --arg n "$name" '{providerAlias:"oc",id:$i,type:"llm",name:$n}')")"
    if [ "$code" = "200" ]; then
      if jq -e '.added == true' "$BODY_FILE" >/dev/null 2>&1; then
        say "+ oc/$id"; added=$((added + 1))
      else
        say "= oc/$id (already there)"
      fi
    else
      say "! oc/$id failed (http $code): $(head -c 160 "$BODY_FILE")"
    fi
    code="$(request PUT /api/models/alias \
      "$(jq -nc --arg m "oc/$id" --arg a "$alias" '{model:$m,alias:$a}')")"
    if [ "$code" = "200" ]; then alias_added=$((alias_added + 1)); else say "! alias $alias failed (http $code)"; fi
  done
  say ""
  say "done: $added new model(s), $alias_added alias(es) refreshed."
  say "call them as oc/<id> or with the short alias (e.g. free-deepseek)."
}

cmd_alias() {
  need_base; need_cookie
  [ $# -eq 2 ] || die "usage: $0 alias <alias> <provider/model>"
  local code
  code="$(request PUT /api/models/alias "$(jq -nc --arg m "$2" --arg a "$1" '{model:$m,alias:$a}')")"
  [ "$code" = "200" ] || { say "failed (http $code): $(cat "$BODY_FILE")"; return 1; }
  say "alias $1 -> $2"
}

cmd_add_zen() {
  # Wire a paid OpenCode (Zen) key so glm-5.3-flash and friends work through 9Router.
  need_base; need_cookie
  local key="${OPENCODE_API_KEY:-}" nodeid
  if [ -z "$key" ]; then
    printf 'OpenCode Zen API key: '
    stty -echo 2>/dev/null || true
    read -r key
    stty echo 2>/dev/null || true
    printf '\n'
  fi
  [ -n "$key" ] || die "empty key"
  nodeid="$( [ -s "$NODEFILE" ] && cat "$NODEFILE" || true )"
  if [ -z "$nodeid" ]; then
    local code
    code="$(request POST /api/provider-nodes \
      '{"name":"OpenCode Zen","prefix":"zen","apiType":"chat","baseUrl":"https://opencode.ai/zen/v1","type":"openai-compatible"}')"
    [ "$code" = "200" ] || [ "$code" = "201" ] || { say "node create failed (http $code): $(cat "$BODY_FILE")"; return 1; }
    nodeid="$(jq -r '.node.id // .id' "$BODY_FILE")"
    mkdir -p "$STATE"; printf '%s' "$nodeid" >"$NODEFILE"
    say "created provider node: $nodeid"
  fi
  local code
  code="$(request POST /api/providers "$(jq -nc --arg p "$nodeid" --arg k "$key" '{provider:$p,apiKey:$k,name:"OpenCode Zen"}')")"
  [ "$code" = "200" ] || [ "$code" = "201" ] || { say "connection create failed (http $code): $(cat "$BODY_FILE")"; return 1; }
  say "stored OpenCode Zen credential"
  for m in glm-5.3-flash glm-5.3; do
    request POST /api/models/custom \
      "$(jq -nc --arg i "$m" '{providerAlias:"zen",id:$i,type:"llm",name:($i + " (OpenCode Zen)")}')" >/dev/null || true
  done
  say "models ready: zen/glm-5.3-flash, zen/glm-5.3 (billed to your Zen account)"
}

cmd_test() {
  need_base; need_key
  local model="${1:-oc/deepseek-v4.1-flash-free}"
  local payload code
  payload="$(jq -nc --arg m "$model" '{model:$m,messages:[{role:"user",content:"Reply with the single word: ok"}],max_tokens:16}')"
  code="$(request_api POST /v1/chat/completions "$payload")"
  if [ "$code" = "200" ]; then
    say "OK  $model"
    jq -r '.choices[0].message.content // "(empty content)"' "$BODY_FILE" | head -3
    jq -r 'if .usage then "tokens: \(.usage.total_tokens // "-")  cost: \(.cost // 0)" else empty end' "$BODY_FILE"
  else
    say "FAILED  $model  (http $code)"
    explain_failure "$(cat "$BODY_FILE")" "$code"
    return 1
  fi
}

cmd_doctor() {
  need_base
  say "gateway : $BASE"
  local code
  code="$(request GET /api/health || true)"
  if [ "$code" = "200" ]; then say "health  : ok"; else say "health  : FAILED (http ${code:-?})"; fi
  code="$(request GET /api/keys || true)"
  if [ "$code" = "200" ]; then say "login   : ok"; else say "login   : not logged in (run '$0 login')"; fi
  if [ -s "$KEYFILE" ] || [ -n "${NINE_ROUTER_KEY:-}" ]; then
    need_key
    code="$(request_api GET /v1/models || true)"
    if [ "$code" = "200" ]; then
      say "api key : ok, $(jq '.data | length' "$BODY_FILE") models visible"
    else
      say "api key : FAILED (http ${code:-?})"
    fi
    cmd_test "${1:-oc/deepseek-v4.1-flash-free}" || true
  else
    say "api key : none yet (run '$0 key <name>')"
  fi
}

usage() {
  cat <<EOF
9router.sh - manage a self-hosted 9Router

usage: NINE_ROUTER_URL=https://your-app.up.railway.app $0 <command>

  login                     log in with NINE_ROUTER_PASSWORD and store the cookie
  logout                    drop the stored cookie
  key [name]                create an API key, print it and store it locally
  keys                      list API keys
  models [--all]            list models through /v1 (default: oc/* only)
  add-free-models           register the free OpenCode models + short aliases
  alias <alias> <model>     point a short name at a model
  add-zen                   wire a paid OpenCode Zen key (glm-5.3-flash, glm-5.3)
  test [model]              one chat completion through the gateway
  doctor [model]            health, login, key and a real completion
  key-help                  notes about keys and model ids

environment:
  NINE_ROUTER_URL       required, panel base URL
  NINE_ROUTER_PASSWORD  panel password (prompted when missing)
  NINE_ROUTER_KEY       optional API key (else \$NINE_ROUTER_STATE_DIR/api-key)
  NINE_ROUTER_STATE_DIR default ~/.config/9router-cli
  OPENCODE_API_KEY      optional, used by add-zen
EOF
}

key_help() {
  cat <<'EOF'
Free model ids live under the `oc/` prefix (OpenCode free lane, no account):
  oc/deepseek-v4.1-flash-free   oc/mimo-v2.6-flash-free   oc/big-pickle
  oc/iceman-free                oc/flint-40b-free         oc/hy4-flash-free
  oc/nemotron-3.5-lightning-free  oc/nemotron-3.5-super-vl-free
  oc/seaglass-alpha-free        oc/subq-savant-1.4-free

Not free (upstream asks for a paid OpenCode key): glm-5.3-flash, glm-5.3,
deepseek-v4.1-flash (without -free), claude-*, gpt-*, gemini-*.
Use `add-zen` with an OpenCode Zen key for those; they are then zen/<id>.
EOF
}

need_deps
cmd="${1:-}"; shift || true
case "$cmd" in
  login) cmd_login "$@" ;;
  logout) cmd_logout ;;
  key) cmd_key "$@" ;;
  keys) cmd_keys ;;
  models) cmd_models "$@" ;;
  add-free-models) cmd_add_free_models ;;
  alias) cmd_alias "$@" ;;
  add-zen) cmd_add_zen ;;
  test) cmd_test "$@" ;;
  doctor) cmd_doctor "$@" ;;
  key-help) key_help ;;
  ""|-h|--help|help) usage ;;
  *) usage; die "unknown command: $cmd" ;;
esac
