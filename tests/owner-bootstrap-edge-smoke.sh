#!/usr/bin/env bash
set -euo pipefail
set +x

: "${API_URL:?}"
: "${ANON_KEY:?}"
: "${SERVICE_ROLE_KEY:?}"
: "${DB_URL:?}"

FUNCTION_URL="${API_URL%/}/functions/v1/owner-bootstrap"
PASSWORD='AtackTest!2026Bootstrap'
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

new_uuid() {
  if command -v uuidgen >/dev/null 2>&1; then uuidgen | tr '[:upper:]' '[:lower:]'
  else cat /proc/sys/kernel/random/uuid
  fi
}

post_bootstrap() {
  local key="$1" store="$2" failpoint="${3:-}"
  local output="$4"
  local status
  local -a headers=(-H "apikey: $ANON_KEY" -H 'Content-Type: application/json')
  if [[ -n "$failpoint" ]]; then headers+=(-H "x-atack-test-failpoint: $failpoint"); fi
  status="$(curl --silent --show-error --output "$output" --write-out '%{http_code}' \
    -X POST "$FUNCTION_URL" "${headers[@]}" \
    --data "$(jq -cn --arg key "$key" --arg store "$store" --arg password "$PASSWORD" \
      '{idempotency_key:$key,store_name:$store,full_name:"ATACK CI Owner",password:$password}')")"
  printf '%s' "$status"
}

assert_http() {
  local expected="$1" actual="$2" label="$3"
  if [[ "$actual" != "$expected" ]]; then
    echo "FAIL: $label returned HTTP $actual; expected $expected"
    if [[ -n "${BOOTSTRAP_DIAGNOSTIC_BODY:-}" && -f "$BOOTSTRAP_DIAGNOSTIC_BODY" ]]; then
      echo "Response body: $(cat "$BOOTSTRAP_DIAGNOSTIC_BODY")"
    fi
    exit 1
  fi
}

wait_for_function() {
  for _ in $(seq 1 45); do
    local code
    code="$(curl --silent --output /dev/null --write-out '%{http_code}' \
      -X POST "$FUNCTION_URL" -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' \
      --data '{} ' || true)"
    if [[ "$code" == "400" ]]; then return 0; fi
    sleep 2
  done
  echo "FAIL: owner-bootstrap Edge Function did not become ready"
  if [[ -f /tmp/owner-bootstrap-edge.log ]]; then
    echo "--- owner-bootstrap Edge Function startup log (last 80 lines) ---"
    tail -n 80 /tmp/owner-bootstrap-edge.log
  fi
  exit 1
}

wait_for_function

# Failure after Auth creates the identity but before its UID is recorded: retry must find and attach that same identity.
KEY_AUTH="$(new_uuid)"
CODE="$(post_bootstrap "$KEY_AUTH" "ATACK CI Auth Retry" after_auth_create "$TMP_DIR/auth-fail.json")"
assert_http 503 "$CODE" "injected after-auth failure"
CODE="$(post_bootstrap "$KEY_AUTH" "ATACK CI Auth Retry" "" "$TMP_DIR/auth-ok.json")"
BOOTSTRAP_DIAGNOSTIC_BODY="$TMP_DIR/auth-ok.json" assert_http 200 "$CODE" "retry after Auth creation"
STORE_AUTH="$(jq -r '.store_id // empty' "$TMP_DIR/auth-ok.json")"
USER_AUTH="$(jq -r '.app_user_id // empty' "$TMP_DIR/auth-ok.json")"
[[ -n "$STORE_AUTH" && -n "$USER_AUTH" ]] || { echo "FAIL: successful Auth retry omitted owner IDs"; exit 1; }
jq -e '.ok == true and (.session.access_token|type=="string") and (.session.refresh_token|type=="string") and (has("internal_email")|not) and (has("generated_username")|not)' "$TMP_DIR/auth-ok.json" >/dev/null

# Idempotent replay must return the same store and owner profile.
CODE="$(post_bootstrap "$KEY_AUTH" "ATACK CI Auth Retry" "" "$TMP_DIR/replay.json")"
assert_http 200 "$CODE" "same-key replay"
[[ "$(jq -r '.store_id' "$TMP_DIR/replay.json")" == "$STORE_AUTH" ]] || { echo "FAIL: replay created/returned a different store"; exit 1; }
[[ "$(jq -r '.app_user_id' "$TMP_DIR/replay.json")" == "$USER_AUTH" ]] || { echo "FAIL: replay returned a different owner profile"; exit 1; }

# A key cannot be rebound to different business data.
CODE="$(post_bootstrap "$KEY_AUTH" "Different Store Name" "" "$TMP_DIR/mismatch.json")"
assert_http 409 "$CODE" "idempotency payload mismatch"

# Existing Auth identity must reject a wrong password and never issue a session.
WRONG_PASSWORD='WrongPassword!2026'
STATUS="$(curl --silent --show-error --output "$TMP_DIR/wrong-password.json" --write-out '%{http_code}' \
  -X POST "$FUNCTION_URL" -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' \
  --data "$(jq -cn --arg key "$KEY_AUTH" --arg password "$WRONG_PASSWORD" \
    '{idempotency_key:$key,store_name:"ATACK CI Auth Retry",full_name:"ATACK CI Owner",password:$password}')")"
assert_http 401 "$STATUS" "wrong-password retry"
jq -e 'has("session")|not' "$TMP_DIR/wrong-password.json" >/dev/null

# Failure after the store transaction commits: retry must discover it and only complete the ledger.
KEY_STORE="$(new_uuid)"
CODE="$(post_bootstrap "$KEY_STORE" "ATACK CI Store Retry" after_store "$TMP_DIR/store-fail.json")"
assert_http 503 "$CODE" "injected after-store failure"
CODE="$(post_bootstrap "$KEY_STORE" "ATACK CI Store Retry" "" "$TMP_DIR/store-ok.json")"
assert_http 200 "$CODE" "retry after store commit"
STORE_ID="$(jq -r '.store_id // empty' "$TMP_DIR/store-ok.json")"
USER_ID="$(jq -r '.app_user_id // empty' "$TMP_DIR/store-ok.json")"
[[ -n "$STORE_ID" && -n "$USER_ID" ]] || { echo "FAIL: recovered store retry omitted owner IDs"; exit 1; }

# Verify exactly one Auth identity and one active owner profile exist per test request.
EMAIL_SUFFIX="$(printf '%s' "$KEY_AUTH" | tr '[:upper:]' '[:lower:]' | sha256sum | awk '{print $1}')"
EMAIL="owner-${EMAIL_SUFFIX}@auth.atack.invalid"
AUTH_COUNT="$(psql "$DB_URL" -Atqc "SELECT count(*) FROM auth.users WHERE email = '$EMAIL'")"
PROFILE_COUNT="$(psql "$DB_URL" -Atqc "SELECT count(*) FROM public.users u JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner' WHERE u.auth_user_id = (SELECT id FROM auth.users WHERE email = '$EMAIL') AND u.is_active")"
[[ "$AUTH_COUNT" == "1" && "$PROFILE_COUNT" == "1" ]] || { echo "FAIL: duplicate Auth identity/active owner profile detected"; exit 1; }

STORE_EMAIL_SUFFIX="$(printf '%s' "$KEY_STORE" | tr '[:upper:]' '[:lower:]' | sha256sum | awk '{print $1}')"
STORE_EMAIL="owner-${STORE_EMAIL_SUFFIX}@auth.atack.invalid"
STORE_AUTH_COUNT="$(psql "$DB_URL" -Atqc "SELECT count(*) FROM auth.users WHERE email = '$STORE_EMAIL'")"
STORE_PROFILE_COUNT="$(psql "$DB_URL" -Atqc "SELECT count(*) FROM public.users u JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_id = 'owner' WHERE u.auth_user_id = (SELECT id FROM auth.users WHERE email = '$STORE_EMAIL') AND u.is_active")"
[[ "$STORE_AUTH_COUNT" == "1" && "$STORE_PROFILE_COUNT" == "1" ]] || { echo "FAIL: duplicate Auth identity/owner profile after store retry"; exit 1; }

echo "PASS: owner-bootstrap Edge Function success, replay, mismatch, password proof, Auth crash recovery, store crash recovery, and duplicate guards"
