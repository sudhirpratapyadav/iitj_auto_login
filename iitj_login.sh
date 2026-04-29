#!/usr/bin/env bash
# IITJ FortiGate captive portal auto-login.
# Probes connectivity, logs in if needed, exits. Driven by a systemd timer.

set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CRED_FILE="${IITJ_CRED_FILE:-$SCRIPT_DIR/.credentials.json}"
LOG_DIR="${IITJ_LOG_DIR:-$SCRIPT_DIR/logs}"
LOG_FILE="$LOG_DIR/iitj_login.log"
STATE_FILE="$LOG_DIR/state"
FAIL_FILE="$LOG_DIR/fail_count"
LAST_FAIL_FILE="$LOG_DIR/last_fail"
mkdir -p "$LOG_DIR"

log() {
  local level="$1"; shift
  printf "%s [%s] %s\n" "$(date "+%Y-%m-%d %H:%M:%S")" "$level" "$*" >> "$LOG_FILE"
}
log_info()  { log "INFO"  "$@"; }
log_warn()  { log "WARN"  "$@"; }
log_error() { log "ERROR" "$@"; }
log_debug() { log "DEBUG" "$@"; }

if [ -f "$LOG_FILE" ] && [ "$(stat -c%s "$LOG_FILE")" -gt 5242880 ]; then
  mv "$LOG_FILE" "$LOG_FILE.1"
  log_info "rotated log file"
fi

if [ ! -r "$CRED_FILE" ]; then
  log_error "credentials file not found or not readable: $CRED_FILE"
  exit 2
fi

read_field() {
  python3 -c "import json,sys; print(json.load(open('$CRED_FILE'))['$1'])" 2>/dev/null
}
USERNAME=$(read_field username)
PASSWORD=$(read_field password)
PORTAL_HOST=$(read_field portal_host)
PORTAL_PORT=$(read_field portal_port)

if [ -z "$USERNAME" ] || [ -z "$PASSWORD" ] || [ -z "$PORTAL_HOST" ] || [ -z "$PORTAL_PORT" ]; then
  log_error "failed to parse credentials.json (missing fields)"
  exit 2
fi

PROBE_URL="http://detectportal.firefox.com/success.txt"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"

probe_body=$(curl -s -m 8 "$PROBE_URL" 2>/dev/null || true)
if [ "$probe_body" = "success" ]; then
  prev_state="unknown"
  [ -f "$STATE_FILE" ] && prev_state=$(cat "$STATE_FILE")
  if [ "$prev_state" != "online" ]; then
    log_info "ONLINE (state transition: $prev_state -> online)"
    echo "online" > "$STATE_FILE"
  fi
  exit 0
fi

log_warn "probe failed (body_len=${#probe_body}) -- captive portal active"
echo "offline" > "$STATE_FILE"

fail_count=0
[ -f "$FAIL_FILE" ] && fail_count=$(cat "$FAIL_FILE")
last_fail=0
[ -f "$LAST_FAIL_FILE" ] && last_fail=$(cat "$LAST_FAIL_FILE")
now=$(date +%s)
if [ $((now - last_fail)) -gt 300 ]; then
  fail_count=0
  echo 0 > "$FAIL_FILE"
fi
if [ "$fail_count" -ge 3 ]; then
  log_warn "in backoff (fail_count=$fail_count); skipping this run"
  exit 0
fi

log_info "fetching fresh magic token"
redirect_html=$(curl -s -m 10 http://example.com 2>/dev/null || true)
magic=$(printf "%s" "$redirect_html" | grep -oE "fgtauth\?[a-f0-9]+" | head -1 | sed "s/fgtauth?//")

if [ -z "$magic" ]; then
  recheck=$(curl -s -m 5 "$PROBE_URL" 2>/dev/null || true)
  if [ "$recheck" = "success" ]; then
    log_info "race detected -- became online before login attempt"
    echo "online" > "$STATE_FILE"
    exit 0
  fi
  log_error "no magic token in redirect response. snippet: $(printf "%s" "$redirect_html" | tr -d "\n" | head -c 200)"
  echo "$now" > "$LAST_FAIL_FILE"
  echo $((fail_count + 1)) > "$FAIL_FILE"
  exit 1
fi
log_debug "magic=$magic"

post_url="https://${PORTAL_HOST}:${PORTAL_PORT}/"
log_info "POSTing login (user=$USERNAME)"

response_body=$(mktemp)
trap "rm -f $response_body" EXIT

http_code=$(curl -sk -m 15 --http1.1 \
  -A "$UA" \
  -H "Referer: https://${PORTAL_HOST}:${PORTAL_PORT}/fgtauth?${magic}" \
  -H "Origin:  https://${PORTAL_HOST}:${PORTAL_PORT}" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  --data-urlencode "4Tredir=http://example.com/" \
  --data-urlencode "magic=$magic" \
  --data-urlencode "username=$USERNAME" \
  --data-urlencode "password=$PASSWORD" \
  -o "$response_body" \
  -w "%{http_code}" \
  "$post_url" 2>>"$LOG_FILE" || echo "000")

log_debug "POST returned http=$http_code, body_size=$(wc -c < "$response_body" 2>/dev/null || echo 0)"

sleep 2
verify=$(curl -s -m 8 "$PROBE_URL" 2>/dev/null || true)
if [ "$verify" = "success" ]; then
  log_info "LOGIN SUCCESS (verified online)"
  echo "online" > "$STATE_FILE"
  echo 0 > "$FAIL_FILE"
  exit 0
fi

status_text=$(sed -e "s/<[^>]*>//g" "$response_body" 2>/dev/null \
              | grep -iE "fail|success|authent|denied|incorrect|invalid|welcome" \
              | tr -s "[:space:]" " " | head -c 300)
log_error "LOGIN FAILED (http=$http_code). portal_msg: ${status_text:-<empty>}"
echo "$now" > "$LAST_FAIL_FILE"
echo $((fail_count + 1)) > "$FAIL_FILE"
exit 1
