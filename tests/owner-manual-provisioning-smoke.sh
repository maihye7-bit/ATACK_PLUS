#!/usr/bin/env bash
set -euo pipefail
set +x

: "${API_URL:?API_URL is required}"
: "${DB_URL:?DB_URL is required}"
: "${ANON_KEY:?ANON_KEY is required}"
: "${SERVICE_ROLE_KEY:?SERVICE_ROLE_KEY is required}"

PASSWORD='AtackManualOwner!2026'
STORE_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
INTERNAL_EMAIL="owner-${STORE_ID}@auth.atack.invalid"
STORE_NAME="Manual owner regression ${GITHUB_RUN_ID:-local}"
FULL_NAME="Manual Owner Regression"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Creating a disposable Dashboard-equivalent internal Auth identity..."
CREATE_BODY="$(jq -nc --arg email "$INTERNAL_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password,email_confirm:true}')"
CREATE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/create.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/admin/users" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H 'Content-Type: application/json' --data "$CREATE_BODY")"
if [[ ! "$CREATE_STATUS" =~ ^2 ]]; then
  echo "FAIL: Auth identity creation returned HTTP $CREATE_STATUS" >&2
  cat "$TMP_DIR/create.json" >&2
  exit 1
fi
AUTH_USER_ID="$(jq -er '.id' "$TMP_DIR/create.json")"
jq -e '.email_confirmed_at != null' "$TMP_DIR/create.json" >/dev/null

run_manual_sql() {
  psql "$DB_URL" -v ON_ERROR_STOP=1 \
    -v store_id="$STORE_ID" \
    -v auth_user_id="$AUTH_USER_ID" \
    -v internal_email="$INTERNAL_EMAIL" \
    -v store_name="$STORE_NAME" \
    -v full_name="$FULL_NAME" \
    -f docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql
}

echo "Applying the same guarded SQL transaction intended for the Supabase SQL Editor..."
run_manual_sql

APP_USER_ID="$(psql "$DB_URL" -Atq -v auth_user_id="$AUTH_USER_ID" <<'SQL'
SELECT id FROM public.users WHERE auth_user_id = :'auth_user_id'::uuid;
SQL
)"
[[ "$APP_USER_ID" =~ ^[0-9a-fA-F-]{36}$ ]] || {
  echo "FAIL: manual transaction did not create an application owner profile" >&2
  exit 1
}

echo "Replaying the exact same provisioning transaction; it must be a no-op..."
run_manual_sql >/dev/null

echo "Checking conflicting replay fails closed..."
if psql "$DB_URL" -v ON_ERROR_STOP=1 \
  -v store_id="$STORE_ID" -v auth_user_id="$AUTH_USER_ID" \
  -v internal_email="$INTERNAL_EMAIL" -v store_name="$STORE_NAME" \
  -v full_name="Different Owner Name" \
  -f docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql >"$TMP_DIR/mismatch.log" 2>&1; then
  echo "FAIL: conflicting manual provisioning replay unexpectedly succeeded" >&2
  exit 1
fi

echo "Signing in with the locator-derived internal email and owner password..."
SIGNIN_BODY="$(jq -nc --arg email "$INTERNAL_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password}')"
SIGNIN_STATUS="$(curl --silent --show-error --output "$TMP_DIR/signin.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$SIGNIN_BODY")"
if [[ ! "$SIGNIN_STATUS" =~ ^2 ]]; then
  echo "FAIL: owner password sign-in returned HTTP $SIGNIN_STATUS" >&2
  cat "$TMP_DIR/signin.json" >&2
  exit 1
fi
OWNER_TOKEN="$(jq -er '.access_token' "$TMP_DIR/signin.json")"
[[ "$(jq -er '.user.id' "$TMP_DIR/signin.json")" == "$AUTH_USER_ID" ]]

echo "Simulating a clean second device using the same non-secret store locator..."
SECOND_DEVICE_EMAIL="owner-${STORE_ID}@auth.atack.invalid"
SECOND_SIGNIN_BODY="$(jq -nc --arg email "$SECOND_DEVICE_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password}')"
SECOND_SIGNIN_STATUS="$(curl --silent --show-error --output "$TMP_DIR/second-signin.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$SECOND_SIGNIN_BODY")"
if [[ ! "$SECOND_SIGNIN_STATUS" =~ ^2 ]] || \
   [[ "$(jq -er '.user.id' "$TMP_DIR/second-signin.json")" != "$AUTH_USER_ID" ]]; then
  echo "FAIL: second-device locator/password sign-in did not resolve the same owner identity" >&2
  exit 1
fi

echo "Checking that the locator alone and an incorrect password cannot authenticate..."
WRONG_PASSWORD_BODY="$(jq -nc --arg email "$INTERNAL_EMAIL" '{email:$email,password:"incorrect-password-for-regression"}')"
WRONG_PASSWORD_STATUS="$(curl --silent --show-error --output "$TMP_DIR/wrong-password.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$WRONG_PASSWORD_BODY")"
if [[ "$WRONG_PASSWORD_STATUS" =~ ^2 ]] || jq -e '.access_token' "$TMP_DIR/wrong-password.json" >/dev/null 2>&1; then
  echo "FAIL: incorrect owner password unexpectedly created a session" >&2
  exit 1
fi

UNKNOWN_STORE_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
UNKNOWN_EMAIL="owner-${UNKNOWN_STORE_ID}@auth.atack.invalid"
UNKNOWN_LOCATOR_BODY="$(jq -nc --arg email "$UNKNOWN_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password}')"
UNKNOWN_LOCATOR_STATUS="$(curl --silent --show-error --output "$TMP_DIR/unknown-locator.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$UNKNOWN_LOCATOR_BODY")"
if [[ "$UNKNOWN_LOCATOR_STATUS" =~ ^2 ]] || jq -e '.access_token' "$TMP_DIR/unknown-locator.json" >/dev/null 2>&1; then
  echo "FAIL: unknown store locator unexpectedly created an owner session" >&2
  exit 1
fi

# Unknown locator and wrong password must be indistinguishable to a client.
# Compare only the public Auth error fields; never print the response bodies.
WRONG_ERROR="$(jq -c '{error_code:(.error_code // .code // null), message:(.msg // .message // null)}' "$TMP_DIR/wrong-password.json")"
UNKNOWN_ERROR="$(jq -c '{error_code:(.error_code // .code // null), message:(.msg // .message // null)}' "$TMP_DIR/unknown-locator.json")"
if [[ "$WRONG_ERROR" == '{"error_code":null,"message":null}' ]] ||
   [[ "$UNKNOWN_ERROR" == '{"error_code":null,"message":null}' ]] ||
   [[ "$WRONG_ERROR" != "$UNKNOWN_ERROR" ]]; then
  echo "FAIL: Auth exposes distinguishable errors for wrong password vs unknown locator" >&2
  exit 1
fi

echo "Verifying owner/store/permission invariants..."
psql "$DB_URL" -v ON_ERROR_STOP=1 \
  -v store_id="$STORE_ID" -v auth_user_id="$AUTH_USER_ID" -v app_user_id="$APP_USER_ID" <<'SQL'
SELECT set_config('atack.manual_test.store_id', :'store_id', false);
SELECT set_config('atack.manual_test.auth_user_id', :'auth_user_id', false);
SELECT set_config('atack.manual_test.app_user_id', :'app_user_id', false);
DO $manual_owner_assert$
DECLARE
  v_store UUID := current_setting('atack.manual_test.store_id')::uuid;
  v_auth UUID := current_setting('atack.manual_test.auth_user_id')::uuid;
  v_user UUID := current_setting('atack.manual_test.app_user_id')::uuid;
BEGIN
  IF (SELECT count(*) FROM public.stores WHERE id = v_store) <> 1
     OR (SELECT count(*) FROM public.users WHERE auth_user_id = v_auth AND id = v_user AND store_id = v_store AND is_active AND password_hash IS NULL) <> 1
     OR (SELECT count(*) FROM public.user_roles WHERE user_id = v_user AND role_id = 'owner') <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.role_permissions rp
       JOIN public.permissions p ON p.id = rp.permission_id
       WHERE rp.role_id = 'owner' AND p.code = 'sync.manage'
     ) THEN
    RAISE EXCEPTION 'Manual first-owner invariants failed';
  END IF;
END
$manual_owner_assert$;
SQL

echo "Checking that the store locator and public anon key cannot register a device without an owner session..."
DEVICE_BODY="$(jq -nc --arg user "$APP_USER_ID" \
  '{p_target_user_id:$user,p_device_name:"Unauthenticated Locator Attempt",p_device_type:"DESKTOP"}')"
ANON_DEVICE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/anon-device.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/rest/v1/rpc/register_sync_device" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$DEVICE_BODY")"
if [[ "$ANON_DEVICE_STATUS" =~ ^2 ]]; then
  echo "FAIL: unauthenticated caller registered a device using only public locator context" >&2
  exit 1
fi

echo "Registering the first device through the authenticated lifecycle RPC..."
DEVICE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/device.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/rest/v1/rpc/register_sync_device" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $OWNER_TOKEN" \
  -H 'Content-Type: application/json' --data "$DEVICE_BODY")"
if [[ ! "$DEVICE_STATUS" =~ ^2 ]]; then
  echo "FAIL: authenticated first-device registration returned HTTP $DEVICE_STATUS" >&2
  cat "$TMP_DIR/device.json" >&2
  exit 1
fi
DEVICE_ID="$(jq -er '.device_id' "$TMP_DIR/device.json")"
DEVICE_TOKEN="$(jq -er '.device_token' "$TMP_DIR/device.json")"

psql "$DB_URL" -v ON_ERROR_STOP=1 -v device_id="$DEVICE_ID" -v device_token="$DEVICE_TOKEN" <<'SQL'
SELECT set_config('atack.manual_test.device_id', :'device_id', false);
SELECT set_config('atack.manual_test.device_token', :'device_token', false);
DO $device_credential_assert$
DECLARE
  v_device UUID := current_setting('atack.manual_test.device_id')::uuid;
  v_token TEXT := current_setting('atack.manual_test.device_token');
  v_expected TEXT := encode(public.atack_digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
BEGIN
  IF (SELECT count(*) FROM public.device_credentials
      WHERE device_id = v_device AND token_hash = v_expected AND revoked_at IS NULL) <> 1 THEN
    RAISE EXCEPTION 'First device token was not stored as exactly one SHA-256 verifier';
  END IF;
END
$device_credential_assert$;
SQL

echo "PASS: manual owner provisioning, exact replay, conflict rejection, first- and second-device locator/password sign-in, invalid credential/locator rejection, anonymous device-registration denial, and authenticated first-device registration."
