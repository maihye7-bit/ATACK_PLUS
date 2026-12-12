#!/usr/bin/env bash
set -euo pipefail
set +x

: "${API_URL:?API_URL is required}"
: "${DB_URL:?DB_URL is required}"
: "${ANON_KEY:?ANON_KEY is required}"
: "${SERVICE_ROLE_KEY:?SERVICE_ROLE_KEY is required}"

API_HOST="${API_URL#*://}"
API_HOST="${API_HOST%%[:/]*}"
DB_AUTHORITY="${DB_URL#*://}"
DB_AUTHORITY="${DB_AUTHORITY#*@}"
DB_HOST="${DB_AUTHORITY%%[:/]*}"
if [[ "$API_URL" != http://* ||
      ( "$API_HOST" != 127.0.0.1 && "$API_HOST" != localhost ) ||
      ( "$DB_HOST" != 127.0.0.1 && "$DB_HOST" != localhost ) ]]; then
  echo "Refusing to run provisioning smoke tests against a non-local Supabase project." >&2
  exit 2
fi

PASSWORD='AtackManualOwner!2026'
STORE_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
OWNER_EMAIL="owner-${STORE_ID}@example.test"
STORE_NAME="Manual owner regression ${GITHUB_RUN_ID:-local}"
FULL_NAME="Manual Owner Regression"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Creating a disposable confirmed owner Auth identity with a test email..."
CREATE_BODY="$(jq -nc --arg email "$OWNER_EMAIL" --arg password "$PASSWORD" \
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

run_manual_sql_for() {
  local store_id="$1" auth_user_id="$2" owner_email="$3"
  local store_name="$4" full_name="$5"
  psql "$DB_URL" -v ON_ERROR_STOP=1 \
    -v store_id="$store_id" \
    -v auth_user_id="$auth_user_id" \
    -v owner_email="$owner_email" \
    -v store_name="$store_name" \
    -v full_name="$full_name" \
    -f docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql
}

run_manual_sql() {
  run_manual_sql_for "$STORE_ID" "$AUTH_USER_ID" "$OWNER_EMAIL" \
    "$STORE_NAME" "$FULL_NAME"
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
  -v owner_email="$OWNER_EMAIL" -v store_name="$STORE_NAME" \
  -v full_name="Different Owner Name" \
  -f docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql >"$TMP_DIR/mismatch.log" 2>&1; then
  echo "FAIL: conflicting manual provisioning replay unexpectedly succeeded" >&2
  exit 1
fi

echo "Signing in with the real owner email and owner password..."
SIGNIN_BODY="$(jq -nc --arg email "$OWNER_EMAIL" --arg password "$PASSWORD" \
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
OWNER_CONTEXT="$(curl --fail-with-body --silent --show-error \
  -X POST "${API_URL%/}/rest/v1/rpc/get_my_account_context" \
  -H "apikey: ${ANON_KEY}" -H "Authorization: Bearer $OWNER_TOKEN" \
  -H 'Content-Type: application/json' --data '{}')"
[[ "$(jq -r '.user_id' <<<"$OWNER_CONTEXT")" == "$APP_USER_ID" ]]
[[ "$(jq -r '.store_id' <<<"$OWNER_CONTEXT")" == "$STORE_ID" ]]
[[ "$(jq -r '.role_id' <<<"$OWNER_CONTEXT")" == "owner" ]]


echo "Simulating a clean second device using the same owner email..."
SECOND_DEVICE_EMAIL="$OWNER_EMAIL"
SECOND_SIGNIN_BODY="$(jq -nc --arg email "$SECOND_DEVICE_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password}')"
SECOND_SIGNIN_STATUS="$(curl --silent --show-error --output "$TMP_DIR/second-signin.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$SECOND_SIGNIN_BODY")"
if [[ ! "$SECOND_SIGNIN_STATUS" =~ ^2 ]] || \
   [[ "$(jq -er '.user.id' "$TMP_DIR/second-signin.json")" != "$AUTH_USER_ID" ]]; then
  echo "FAIL: second-device email/password sign-in did not resolve the same owner identity" >&2
  exit 1
fi

echo "Checking that the email alone and an incorrect password cannot authenticate..."
WRONG_PASSWORD_BODY="$(jq -nc --arg email "$OWNER_EMAIL" '{email:$email,password:"incorrect-password-for-regression"}')"
WRONG_PASSWORD_STATUS="$(curl --silent --show-error --output "$TMP_DIR/wrong-password.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$WRONG_PASSWORD_BODY")"
if [[ "$WRONG_PASSWORD_STATUS" =~ ^2 ]] || jq -e '.access_token' "$TMP_DIR/wrong-password.json" >/dev/null 2>&1; then
  echo "FAIL: incorrect owner password unexpectedly created a session" >&2
  exit 1
fi

UNKNOWN_EMAIL_SUFFIX="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
UNKNOWN_EMAIL="unknown-owner-${UNKNOWN_EMAIL_SUFFIX}@example.test"
UNKNOWN_EMAIL_BODY="$(jq -nc --arg email "$UNKNOWN_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password}')"
UNKNOWN_EMAIL_STATUS="$(curl --silent --show-error --output "$TMP_DIR/unknown-email.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$UNKNOWN_EMAIL_BODY")"
if [[ "$UNKNOWN_EMAIL_STATUS" =~ ^2 ]] || jq -e '.access_token' "$TMP_DIR/unknown-email.json" >/dev/null 2>&1; then
  echo "FAIL: unknown email unexpectedly created an owner session" >&2
  exit 1
fi

# Unknown email and wrong password must be indistinguishable to a client.
# Compare only the public Auth error fields; never print the response bodies.
WRONG_ERROR="$(jq -c '{error_code:(.error_code // .code // null), message:(.msg // .message // null)}' "$TMP_DIR/wrong-password.json")"
UNKNOWN_ERROR="$(jq -c '{error_code:(.error_code // .code // null), message:(.msg // .message // null)}' "$TMP_DIR/unknown-email.json")"
if [[ "$WRONG_ERROR" == '{"error_code":null,"message":null}' ]] ||
   [[ "$UNKNOWN_ERROR" == '{"error_code":null,"message":null}' ]] ||
   [[ "$WRONG_ERROR" != "$UNKNOWN_ERROR" ]]; then
  echo "FAIL: Auth exposes distinguishable errors for wrong password vs unknown email" >&2
  exit 1
fi

echo "Verifying owner/store/permission invariants..."
psql "$DB_URL" -v ON_ERROR_STOP=1 \
  -v store_id="$STORE_ID" -v auth_user_id="$AUTH_USER_ID" -v app_user_id="$APP_USER_ID" -v owner_email="$OWNER_EMAIL" <<'SQL'
SELECT set_config('atack.manual_test.store_id', :'store_id', false);
SELECT set_config('atack.manual_test.auth_user_id', :'auth_user_id', false);
SELECT set_config('atack.manual_test.app_user_id', :'app_user_id', false);
SELECT set_config('atack.manual_test.owner_email', :'owner_email', false);
DO $manual_owner_assert$
DECLARE
  v_store UUID := current_setting('atack.manual_test.store_id')::uuid;
  v_auth UUID := current_setting('atack.manual_test.auth_user_id')::uuid;
  v_user UUID := current_setting('atack.manual_test.app_user_id')::uuid;
  v_email TEXT := lower(current_setting('atack.manual_test.owner_email'));
BEGIN
  IF (SELECT count(*) FROM public.stores WHERE id = v_store) <> 1
     OR (SELECT count(*) FROM public.users WHERE auth_user_id = v_auth AND id = v_user AND store_id = v_store AND is_active AND password_hash IS NULL AND lower(email) = v_email) <> 1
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

echo "Checking that the anonymous caller without an owner session cannot register a device without an owner session..."
DEVICE_BODY="$(jq -nc --arg user "$APP_USER_ID" \
  '{p_target_user_id:$user,p_device_name:"Unauthenticated Device Attempt",p_device_type:"DESKTOP"}')"
ANON_DEVICE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/anon-device.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/rest/v1/rpc/register_sync_device" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' --data "$DEVICE_BODY")"
if [[ "$ANON_DEVICE_STATUS" =~ ^2 ]]; then
  echo "FAIL: unauthenticated caller registered a device using only public client context" >&2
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

echo "Provisioning a seller through the authenticated Edge Function..."
SELLER_PHONE_SUFFIX="$(printf '%06d' "$(( $(date +%s) % 1000000 ))")"
SELLER_PHONE="0550${SELLER_PHONE_SUFFIX}"
SELLER_PHONE_E164="+213${SELLER_PHONE:1}"
SELLER_REQUEST_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
SELLER_NAME="Provisioned Seller"

seller_request() {
  local token="$1" idempotency_key="$2" full_name="$3" phone="$4" output="$5"
  curl --silent --show-error --output "$output" --write-out '%{http_code}' \
    -X POST "${API_URL%/}/functions/v1/create-seller-account" \
    -H "apikey: ${ANON_KEY}" -H "Authorization: Bearer ${token}" \
    -H 'Content-Type: application/json' \
    --data "$(jq -nc --arg key "$idempotency_key" --arg name "$full_name" \
      --arg phone "$phone" \
      '{idempotency_key:$key,full_name:$name,phone:$phone}')"
}

SELLER_CREATE_STATUS="$(seller_request "$OWNER_TOKEN" "$SELLER_REQUEST_ID" \
  "$SELLER_NAME" "$SELLER_PHONE" "$TMP_DIR/seller-create.json")"
if [[ "$SELLER_CREATE_STATUS" != "200" ]]; then
  echo "FAIL: owner seller provisioning returned HTTP $SELLER_CREATE_STATUS" >&2
  cat "$TMP_DIR/seller-create.json" >&2
  exit 1
fi
SELLER_APP_USER_ID="$(jq -er '.user_id' "$TMP_DIR/seller-create.json")"
SELLER_TEMP_PASSWORD="$(jq -er '.temporary_password' "$TMP_DIR/seller-create.json")"
[[ "$(jq -er '.phone' "$TMP_DIR/seller-create.json")" == "$SELLER_PHONE_E164" ]]

echo "Verifying exact seller-provisioning replay returns the same identity and temporary password..."
SELLER_REPLAY_STATUS="$(seller_request "$OWNER_TOKEN" "$SELLER_REQUEST_ID" \
  "$SELLER_NAME" "$SELLER_PHONE" "$TMP_DIR/seller-replay.json")"
if [[ "$SELLER_REPLAY_STATUS" != "200" ]] ||
   [[ "$(jq -er '.user_id' "$TMP_DIR/seller-replay.json")" != "$SELLER_APP_USER_ID" ]] ||
   [[ "$(jq -er '.temporary_password' "$TMP_DIR/seller-replay.json")" != "$SELLER_TEMP_PASSWORD" ]]; then
  echo "FAIL: exact seller-provisioning retry did not replay the original result" >&2
  exit 1
fi

echo "Creating a second disposable owner in another store to verify request ownership binding..."
OTHER_STORE_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
OTHER_OWNER_EMAIL="owner-${OTHER_STORE_ID}@example.test"
OTHER_CREATE_BODY="$(jq -nc --arg email "$OTHER_OWNER_EMAIL" --arg password "$PASSWORD" \
  '{email:$email,password:$password,email_confirm:true}')"
OTHER_CREATE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/other-owner-create.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/admin/users" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H 'Content-Type: application/json' --data "$OTHER_CREATE_BODY")"
if [[ ! "$OTHER_CREATE_STATUS" =~ ^2 ]]; then
  echo "FAIL: second owner Auth identity creation returned HTTP $OTHER_CREATE_STATUS" >&2
  cat "$TMP_DIR/other-owner-create.json" >&2
  exit 1
fi
OTHER_AUTH_USER_ID="$(jq -er '.id' "$TMP_DIR/other-owner-create.json")"
OTHER_STORE_NAME="Manual owner isolation regression ${GITHUB_RUN_ID:-local}"
run_manual_sql_for "$OTHER_STORE_ID" "$OTHER_AUTH_USER_ID" "$OTHER_OWNER_EMAIL" \
  "$OTHER_STORE_NAME" "Other Manual Owner"
OTHER_SIGNIN_STATUS="$(curl --silent --show-error --output "$TMP_DIR/other-owner-signin.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg email "$OTHER_OWNER_EMAIL" --arg password "$PASSWORD" \
    '{email:$email,password:$password}')")"
if [[ ! "$OTHER_SIGNIN_STATUS" =~ ^2 ]]; then
  echo "FAIL: second owner password sign-in returned HTTP $OTHER_SIGNIN_STATUS" >&2
  cat "$TMP_DIR/other-owner-signin.json" >&2
  exit 1
fi
OTHER_OWNER_TOKEN="$(jq -er '.access_token' "$TMP_DIR/other-owner-signin.json")"
OTHER_OWNER_CONTEXT="$(curl --fail-with-body --silent --show-error \
  -X POST "${API_URL%/}/rest/v1/rpc/get_my_account_context" \
  -H "apikey: ${ANON_KEY}" -H "Authorization: Bearer $OTHER_OWNER_TOKEN" \
  -H 'Content-Type: application/json' --data '{}')"
[[ "$(jq -r '.store_id' <<<"$OTHER_OWNER_CONTEXT")" == "$OTHER_STORE_ID" ]]
[[ "$(jq -r '.role_id' <<<"$OTHER_OWNER_CONTEXT")" == "owner" ]]
OTHER_OWNER_REPLAY_STATUS="$(seller_request "$OTHER_OWNER_TOKEN" "$SELLER_REQUEST_ID" \
  "$SELLER_NAME" "$SELLER_PHONE" "$TMP_DIR/seller-other-owner-replay.json")"
if [[ "$OTHER_OWNER_REPLAY_STATUS" != "409" ]] ||
   ! jq -e '.error == "idempotency_key_reused" and (has("temporary_password") | not)' \
     "$TMP_DIR/seller-other-owner-replay.json" >/dev/null; then
  echo "FAIL: another store owner retrieved or was not denied the original provisioning result" >&2
  exit 1
fi

echo "Signing in as the provisioned seller and checking the returned account context..."
SELLER_PHONE_HASH="$(printf '%s' "$SELLER_PHONE_E164" | sha256sum | awk '{print $1}')"
SELLER_INTERNAL_EMAIL="seller-${SELLER_PHONE_HASH}@auth.atack.invalid"
SELLER_SIGNIN_STATUS="$(curl --silent --show-error --output "$TMP_DIR/seller-signin.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: ${ANON_KEY}" -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg email "$SELLER_INTERNAL_EMAIL" \
    --arg password "$SELLER_TEMP_PASSWORD" '{email:$email,password:$password}')")"
if [[ ! "$SELLER_SIGNIN_STATUS" =~ ^2 ]]; then
  echo "FAIL: provisioned seller could not sign in (HTTP $SELLER_SIGNIN_STATUS)" >&2
  cat "$TMP_DIR/seller-signin.json" >&2
  exit 1
fi
SELLER_AUTH_ID="$(jq -er '.user.id' "$TMP_DIR/seller-signin.json")"
SELLER_TOKEN="$(jq -er '.access_token' "$TMP_DIR/seller-signin.json")"
SELLER_CONTEXT="$(curl --fail-with-body --silent --show-error \
  -X POST "${API_URL%/}/rest/v1/rpc/get_my_account_context" \
  -H "apikey: ${ANON_KEY}" -H "Authorization: Bearer $SELLER_TOKEN" \
  -H 'Content-Type: application/json' --data '{}')"
[[ "$(jq -r '.user_id' <<<"$SELLER_CONTEXT")" == "$SELLER_APP_USER_ID" ]]
[[ "$(jq -r '.store_id' <<<"$SELLER_CONTEXT")" == "$STORE_ID" ]]
[[ "$(jq -r '.role_id' <<<"$SELLER_CONTEXT")" == "cashier" ]]
[[ "$(jq -r '.phone' <<<"$SELLER_CONTEXT")" == "$SELLER_PHONE_E164" ]]

echo "Checking that another authenticated user cannot replay the owner's request..."
OTHER_IDENTITY_REPLAY_STATUS="$(seller_request "$SELLER_TOKEN" "$SELLER_REQUEST_ID" \
  "$SELLER_NAME" "$SELLER_PHONE" "$TMP_DIR/seller-other-identity-replay.json")"
if [[ "$OTHER_IDENTITY_REPLAY_STATUS" != "403" ]] ||
   ! jq -e '.error == "owner_permission_required" and (has("temporary_password") | not)' \
     "$TMP_DIR/seller-other-identity-replay.json" >/dev/null; then
  echo "FAIL: another identity retrieved or was not denied the seller provisioning result" >&2
  exit 1
fi

psql "$DB_URL" -v ON_ERROR_STOP=1 \
  -v auth_user_id="$SELLER_AUTH_ID" -v app_user_id="$SELLER_APP_USER_ID" \
  -v store_id="$STORE_ID" -v request_id="$SELLER_REQUEST_ID" <<'SQL'
SELECT set_config('atack.seller_test.auth_user_id', :'auth_user_id', false);
SELECT set_config('atack.seller_test.app_user_id', :'app_user_id', false);
SELECT set_config('atack.seller_test.store_id', :'store_id', false);
SELECT set_config('atack.seller_test.request_id', :'request_id', false);
DO $seller_provisioning_assert$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    JOIN public.user_roles ur ON ur.user_id=u.id AND ur.role_id='cashier'
    WHERE u.id=current_setting('atack.seller_test.app_user_id')::uuid
      AND u.auth_user_id=current_setting('atack.seller_test.auth_user_id')::uuid
      AND u.store_id=current_setting('atack.seller_test.store_id')::uuid
      AND u.is_active=TRUE
  ) OR NOT EXISTS (
    SELECT 1 FROM public.seller_provisioning_requests
    WHERE idempotency_key=current_setting('atack.seller_test.request_id')::uuid
      AND status='COMPLETED'
      AND auth_user_id=current_setting('atack.seller_test.auth_user_id')::uuid
      AND app_user_id=current_setting('atack.seller_test.app_user_id')::uuid
  ) THEN
    RAISE EXCEPTION 'Seller Auth/profile/request linkage is incomplete';
  END IF;
END
$seller_provisioning_assert$;
SQL

echo "Checking duplicate-phone, changed-payload replay and seller-authorization rejection..."
CHANGED_REPLAY_STATUS="$(seller_request "$OWNER_TOKEN" "$SELLER_REQUEST_ID" \
  "Changed Seller Name" "$SELLER_PHONE" "$TMP_DIR/seller-changed-replay.json")"
[[ "$CHANGED_REPLAY_STATUS" == "409" ]] &&
  jq -e '.error == "idempotency_key_reused"' "$TMP_DIR/seller-changed-replay.json" >/dev/null || {
    echo "FAIL: changed seller payload was not rejected" >&2; exit 1;
  }

DUPLICATE_REQUEST_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
DUPLICATE_PHONE_STATUS="$(seller_request "$OWNER_TOKEN" "$DUPLICATE_REQUEST_ID" \
  "Duplicate Phone Seller" "$SELLER_PHONE" "$TMP_DIR/seller-duplicate-phone.json")"
[[ "$DUPLICATE_PHONE_STATUS" == "409" ]] &&
  jq -e '.error == "seller_phone_in_use"' "$TMP_DIR/seller-duplicate-phone.json" >/dev/null || {
    echo "FAIL: globally duplicate seller phone was not rejected" >&2; exit 1;
  }

UNAUTHORIZED_REQUEST_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
UNAUTHORIZED_PHONE="0551${SELLER_PHONE_SUFFIX}"
UNAUTHORIZED_STATUS="$(seller_request "$SELLER_TOKEN" "$UNAUTHORIZED_REQUEST_ID" \
  "Unauthorized Seller" "$UNAUTHORIZED_PHONE" "$TMP_DIR/seller-unauthorized.json")"
[[ "$UNAUTHORIZED_STATUS" == "403" ]] &&
  jq -e '.error == "owner_permission_required"' "$TMP_DIR/seller-unauthorized.json" >/dev/null || {
    echo "FAIL: seller was able to provision another seller" >&2; exit 1;
  }

echo "PASS: manual owner provisioning, owner/seller identity linkage, seller password sign-in, idempotent provisioning replay, global phone uniqueness, seller authorization denial, and device registration."
