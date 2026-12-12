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
  echo "Refusing to run seller-provisioning E2E against a non-local Supabase project." >&2
  exit 2
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
OWNER_PASSWORD='AtackE2EOwner!2026'
STORE_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
OWNER_EMAIL="owner-${STORE_ID}@example.test"
STORE_NAME="Seller lookup E2E ${GITHUB_RUN_ID:-local}"
OWNER_NAME="Seller Lookup E2E Owner"

echo "Creating disposable owner Auth identity and application profile..."
OWNER_CREATE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/owner-create.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/admin/users" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg email "$OWNER_EMAIL" --arg password "$OWNER_PASSWORD" \
    '{email:$email,password:$password,email_confirm:true}')")"
if [[ ! "$OWNER_CREATE_STATUS" =~ ^2 ]]; then
  echo "FAIL: E2E owner Auth creation returned HTTP $OWNER_CREATE_STATUS" >&2
  cat "$TMP_DIR/owner-create.json" >&2
  exit 1
fi
OWNER_AUTH_ID="$(jq -er '.id' "$TMP_DIR/owner-create.json")"
psql "$DB_URL" -v ON_ERROR_STOP=1 \
  -v store_id="$STORE_ID" -v auth_user_id="$OWNER_AUTH_ID" \
  -v owner_email="$OWNER_EMAIL" -v store_name="$STORE_NAME" \
  -v full_name="$OWNER_NAME" -f docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql >/dev/null

OWNER_SIGNIN_STATUS="$(curl --silent --show-error --output "$TMP_DIR/owner-signin.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg email "$OWNER_EMAIL" --arg password "$OWNER_PASSWORD" \
    '{email:$email,password:$password}')")"
if [[ ! "$OWNER_SIGNIN_STATUS" =~ ^2 ]]; then
  echo "FAIL: E2E owner sign-in returned HTTP $OWNER_SIGNIN_STATUS" >&2
  cat "$TMP_DIR/owner-signin.json" >&2
  exit 1
fi
OWNER_TOKEN="$(jq -er '.access_token' "$TMP_DIR/owner-signin.json")"
OWNER_CONTEXT="$(curl --fail-with-body --silent --show-error \
  -X POST "${API_URL%/}/rest/v1/rpc/get_my_account_context" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $OWNER_TOKEN" \
  -H 'Content-Type: application/json' --data '{}')"
[[ "$(jq -r '.store_id' <<<"$OWNER_CONTEXT")" == "$STORE_ID" ]]
[[ "$(jq -r '.role_id' <<<"$OWNER_CONTEXT")" == "owner" ]]


echo "Reserving seller provisioning request before creating the existing profile..."
SELLER_PHONE_SUFFIX="$(printf '%06d' "$(( $(date +%s) % 1000000 ))")"
# Keep this recovery scenario in a separate test-number range from the owner provisioning smoke test (0550).
SELLER_PHONE="0552${SELLER_PHONE_SUFFIX}"
SELLER_PHONE_E164="+213${SELLER_PHONE:1}"
SELLER_NAME="Seller Lookup Fallback E2E"
REQUEST_ID="$(cat /proc/sys/kernel/random/uuid | tr '[:upper:]' '[:lower:]')"
SELLER_PHONE_HASH="$(printf '%s' "$SELLER_PHONE_E164" | sha256sum | awk '{print $1}')"
SELLER_INTERNAL_EMAIL="seller-${SELLER_PHONE_HASH}@auth.atack.invalid"
SELLER_USERNAME="seller_${REQUEST_ID//-/}"
REQUEST_HASH="$(printf '%s\n%s' "$SELLER_NAME" "$SELLER_PHONE_E164" | sha256sum | awk '{print $1}')"

RESERVE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/reserve.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/rest/v1/rpc/reserve_seller_provisioning" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $OWNER_TOKEN" \
  -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg key "$REQUEST_ID" --arg name "$SELLER_NAME" \
    --arg phone "$SELLER_PHONE_E164" --arg phone_hash "$SELLER_PHONE_HASH" \
    --arg email "$SELLER_INTERNAL_EMAIL" --arg username "$SELLER_USERNAME" \
    --arg request_hash "$REQUEST_HASH" \
    '{p_idempotency_key:$key,p_full_name:$name,p_phone_normalized:$phone,p_phone_hash:$phone_hash,p_internal_email:$email,p_generated_username:$username,p_request_hash:$request_hash}')")"
if [[ ! "$RESERVE_STATUS" =~ ^2 ]]; then
  echo "FAIL: seller reservation returned HTTP $RESERVE_STATUS" >&2
  cat "$TMP_DIR/reserve.json" >&2
  exit 1
fi
jq -e --arg key "$REQUEST_ID" '.idempotency_key == $key and .status == "RESERVED" and .auth_user_id == null and .app_user_id == null' \
  "$TMP_DIR/reserve.json" >/dev/null

echo "Creating the seller Auth identity and attaching it to the reservation..."
SELLER_AUTH_PASSWORD='AtackExistingSeller!2026'
SELLER_AUTH_CREATE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/seller-auth-create.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/auth/v1/admin/users" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg email "$SELLER_INTERNAL_EMAIL" --arg password "$SELLER_AUTH_PASSWORD" \
    '{email:$email,password:$password,email_confirm:true}')")"
if [[ ! "$SELLER_AUTH_CREATE_STATUS" =~ ^2 ]]; then
  echo "FAIL: seller Auth identity creation returned HTTP $SELLER_AUTH_CREATE_STATUS" >&2
  cat "$TMP_DIR/seller-auth-create.json" >&2
  exit 1
fi
SELLER_AUTH_ID="$(jq -er '.id' "$TMP_DIR/seller-auth-create.json")"

ATTACH_STATUS="$(curl --silent --show-error --output "$TMP_DIR/attach.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/rest/v1/rpc/attach_seller_auth_identity" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg key "$REQUEST_ID" --arg auth_id "$SELLER_AUTH_ID" \
    '{p_idempotency_key:$key,p_auth_user_id:$auth_id}')")"
if [[ ! "$ATTACH_STATUS" =~ ^2 ]]; then
  echo "FAIL: attaching seller Auth identity returned HTTP $ATTACH_STATUS" >&2
  cat "$TMP_DIR/attach.json" >&2
  exit 1
fi

echo "Creating an existing application profile so Edge Function must use its recovery fallback..."
PROFILE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/profile-create.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/rest/v1/rpc/create_store_user_profile" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $OWNER_TOKEN" \
  -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg auth_id "$SELLER_AUTH_ID" --arg username "$SELLER_USERNAME" \
    --arg name "$SELLER_NAME" --arg phone "$SELLER_PHONE_E164" \
    '{p_auth_user_id:$auth_id,p_username:$username,p_full_name:$name,p_role_id:"cashier",p_email:null,p_phone:$phone}')")"
if [[ ! "$PROFILE_STATUS" =~ ^2 ]]; then
  echo "FAIL: pre-existing seller profile creation returned HTTP $PROFILE_STATUS" >&2
  cat "$TMP_DIR/profile-create.json" >&2
  exit 1
fi
EXPECTED_APP_USER_ID="$(jq -er '.' "$TMP_DIR/profile-create.json")"

echo "Calling the real create-seller-account Edge Function; create_store_user_profile must reject the duplicate identity and the RPC fallback must recover it..."
EDGE_STATUS="$(curl --silent --show-error --output "$TMP_DIR/edge-response.json" --write-out '%{http_code}' \
  -X POST "${API_URL%/}/functions/v1/create-seller-account" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $OWNER_TOKEN" \
  -H 'Content-Type: application/json' \
  --data "$(jq -nc --arg key "$REQUEST_ID" --arg name "$SELLER_NAME" \
    --arg phone "$SELLER_PHONE" \
    '{idempotency_key:$key,full_name:$name,phone:$phone}')")"
if [[ "$EDGE_STATUS" != "200" ]]; then
  echo "FAIL: Edge Function fallback returned HTTP $EDGE_STATUS" >&2
  cat "$TMP_DIR/edge-response.json" >&2
  echo "Edge Function log tail:" >&2
  tail -n 80 /tmp/create-seller-account-edge.log >&2 || true
  exit 1
fi
jq -e --arg user_id "$EXPECTED_APP_USER_ID" --arg phone "$SELLER_PHONE_E164" \
  '.user_id == $user_id and .phone == $phone and (.temporary_password | type == "string" and length > 0)' \
  "$TMP_DIR/edge-response.json" >/dev/null

echo "Verifying one profile, one Auth identity, and a completed provisioning ledger..."
psql "$DB_URL" -v ON_ERROR_STOP=1 \
  -v store_id="$STORE_ID" -v auth_user_id="$SELLER_AUTH_ID" \
  -v app_user_id="$EXPECTED_APP_USER_ID" -v request_id="$REQUEST_ID" \
  -v phone="$SELLER_PHONE_E164" <<'SQL'
SELECT set_config('atack.seller_e2e.store_id', :'store_id', false);
SELECT set_config('atack.seller_e2e.auth_user_id', :'auth_user_id', false);
SELECT set_config('atack.seller_e2e.app_user_id', :'app_user_id', false);
SELECT set_config('atack.seller_e2e.request_id', :'request_id', false);
SELECT set_config('atack.seller_e2e.phone', :'phone', false);
DO $seller_lookup_e2e$
DECLARE
  v_store UUID := current_setting('atack.seller_e2e.store_id')::uuid;
  v_auth UUID := current_setting('atack.seller_e2e.auth_user_id')::uuid;
  v_app UUID := current_setting('atack.seller_e2e.app_user_id')::uuid;
  v_request UUID := current_setting('atack.seller_e2e.request_id')::uuid;
  v_phone TEXT := current_setting('atack.seller_e2e.phone');
BEGIN
  IF (SELECT count(*) FROM auth.users WHERE id=v_auth) <> 1
     OR (SELECT count(*) FROM public.users WHERE auth_user_id=v_auth) <> 1
     OR (SELECT count(*) FROM public.users
          WHERE id=v_app AND store_id=v_store AND auth_user_id=v_auth
            AND phone_normalized=v_phone AND is_active=TRUE) <> 1
     OR (SELECT count(*) FROM public.user_roles
          WHERE user_id=v_app AND role_id='cashier') <> 1
     OR (SELECT count(*) FROM public.seller_provisioning_requests
          WHERE idempotency_key=v_request AND status='COMPLETED'
            AND auth_user_id=v_auth AND app_user_id=v_app) <> 1 THEN
    RAISE EXCEPTION 'Seller profile lookup fallback did not complete exact identity linkage';
  END IF;
END
$seller_lookup_e2e$;
SQL

echo "Verifying service_role cannot bypass the narrow RPC with direct PostgREST table access..."
DIRECT_STATUS="$(curl --silent --show-error --output "$TMP_DIR/direct-users.json" --write-out '%{http_code}' \
  "${API_URL%/}/rest/v1/users?select=id&auth_user_id=eq.$SELLER_AUTH_ID" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY")"
if [[ "$DIRECT_STATUS" =~ ^2 ]]; then
  echo "FAIL: service_role unexpectedly read public.users directly through PostgREST" >&2
  exit 1
fi

echo "PASS: real Supabase Auth + PostgREST + Edge Function exercised existing-profile recovery through lookup_seller_profile_by_auth; provisioning completed with exactly one linked seller profile and no direct users-table access."
