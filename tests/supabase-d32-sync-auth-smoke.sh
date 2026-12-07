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
  echo "Refusing to run D3.2 Auth smoke tests against a non-local Supabase project." >&2
  exit 2
fi

PASSWORD='AtackPlus-D32-Auth-2026!'
STORE='d1000000-0000-4000-8000-000000000001'
OWNER_ID='d3000000-0000-4000-8000-000000000001'
SELLER_ID='d3000000-0000-4000-8000-000000000002'
CUSTOMER_ID='d4000000-0000-4000-8000-000000000001'
CATEGORY_ID='d4000000-0000-4000-8000-000000000002'
OWNER_INVOICE='d5000000-0000-4000-8000-000000000001'
SELLER_INVOICE='d5000000-0000-4000-8000-000000000002'
PURCHASE_EVENT='d6000000-0000-4000-8000-000000000001'

create_identity() {
  local label="$1"
  local email create_response auth_user_id signin_response
  email="d32-auth-${GITHUB_RUN_ID:-local}-${label}@example.test"
  create_response="$(curl --fail-with-body --silent --show-error \
    -X POST "${API_URL}/auth/v1/admin/users" \
    -H "apikey: ${ANON_KEY}" \
    -H "Authorization: Bearer ${SERVICE_ROLE_KEY}" \
    -H "Content-Type: application/json" \
    --data "$(jq -nc --arg email "$email" --arg password "$PASSWORD" \
      '{email:$email,password:$password,email_confirm:true}')")"
  auth_user_id="$(jq -er '.id' <<<"${create_response}")"
  signin_response="$(curl --fail-with-body --silent --show-error \
    -X POST "${API_URL}/auth/v1/token?grant_type=password" \
    -H "apikey: ${ANON_KEY}" \
    -H "Content-Type: application/json" \
    --data "$(jq -nc --arg email "$email" --arg password "$PASSWORD" \
      '{email:$email,password:$password}')")"
  jq -nc --arg user_id "$auth_user_id" \
    --arg access_token "$(jq -er '.access_token' <<<"${signin_response}")" \
    '{user:{id:$user_id},access_token:$access_token}'
}

rpc_call() {
  local token="$1" function_name="$2" payload="$3"
  local status body
  status="$(curl --silent --show-error -o /tmp/atack-d32-rpc-response.json -w '%{http_code}' \
    -X POST "${API_URL}/rest/v1/rpc/${function_name}" \
    -H "apikey: ${ANON_KEY}" -H "Authorization: Bearer ${token}" \
    -H "Content-Type: application/json" --data "${payload}")"
  body="$(cat /tmp/atack-d32-rpc-response.json)"
  if [[ ! "${status}" =~ ^2 ]]; then
    echo "RPC ${function_name} failed with HTTP ${status}: ${body}" >&2
    return 1
  fi
  printf '%s' "${body}"
}

expect_rpc_error() {
  local label="$1" token="$2" function_name="$3" payload="$4" expected_code="$5"
  local status actual_code
  status="$(curl --silent --show-error -o /tmp/atack-d32-rpc-error.json -w '%{http_code}' \
    -X POST "${API_URL}/rest/v1/rpc/${function_name}" \
    -H "apikey: ${ANON_KEY}" -H "Authorization: Bearer ${token}" \
    -H "Content-Type: application/json" --data "${payload}")"
  actual_code="$(jq -r '.code // empty' /tmp/atack-d32-rpc-error.json)"
  if [[ "${status}" != "400" && "${status}" != "403" ]] || [[ "${actual_code}" != "${expected_code}" ]]; then
    echo "Expected SQLSTATE ${expected_code} for ${label}, got HTTP ${status} / SQLSTATE ${actual_code}" >&2
    cat /tmp/atack-d32-rpc-error.json >&2
    exit 1
  fi
}

echo "Creating real Supabase Auth identities via the local Auth Admin API..."
OWNER_RESPONSE="$(create_identity owner)"
SELLER_RESPONSE="$(create_identity seller)"
OWNER_AUTH_ID="$(jq -er '.user.id' <<<"${OWNER_RESPONSE}")"
OWNER_TOKEN="$(jq -er '.access_token' <<<"${OWNER_RESPONSE}")"
SELLER_AUTH_ID="$(jq -er '.user.id' <<<"${SELLER_RESPONSE}")"
SELLER_TOKEN="$(jq -er '.access_token' <<<"${SELLER_RESPONSE}")"

echo "Seeding isolated owner/seller business records..."
psql "${DB_URL}" -v ON_ERROR_STOP=1 \
  -v store_id="${STORE}" -v owner_id="${OWNER_ID}" -v owner_auth="${OWNER_AUTH_ID}" \
  -v seller_id="${SELLER_ID}" -v seller_auth="${SELLER_AUTH_ID}" \
  -v customer_id="${CUSTOMER_ID}" -v category_id="${CATEGORY_ID}" \
  -v owner_invoice="${OWNER_INVOICE}" -v seller_invoice="${SELLER_INVOICE}" \
  -v purchase_event="${PURCHASE_EVENT}" <<'SQL'
INSERT INTO public.stores(id,name) VALUES (:'store_id'::uuid,'D3.2 real Auth sync store');
INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
VALUES
 (:'owner_id'::uuid,:'owner_auth'::uuid,:'store_id'::uuid,'d32-auth-owner','D3.2 Auth Owner',TRUE),
 (:'seller_id'::uuid,:'seller_auth'::uuid,:'store_id'::uuid,'d32-auth-seller','D3.2 Auth Seller',TRUE);
INSERT INTO public.user_roles(user_id,role_id)
VALUES (:'owner_id'::uuid,'owner'),(:'seller_id'::uuid,'cashier');

INSERT INTO public.customers(id,store_id,code,name,current_debt,credit_balance,is_active)
VALUES (:'customer_id'::uuid,:'store_id'::uuid,'D32-AUTH-CUSTOMER','D3.2 Auth Customer',0,0,TRUE);
INSERT INTO public.categories(id,store_id,name,code,is_active)
VALUES (:'category_id'::uuid,:'store_id'::uuid,'D3.2 Auth Tombstone Category','D32-AUTH-CATEGORY',TRUE);

INSERT INTO public.invoices(
 id,store_id,invoice_number,type,customer_id,invoice_date,total_amount,
 paid_amount,remaining_amount,created_by,status
) VALUES
 (:'owner_invoice'::uuid,:'store_id'::uuid,'D32-AUTH-OWNER-INVOICE','SALE',
  :'customer_id'::uuid,NOW(),10,0,10,:'owner_id'::uuid,'OPEN'),
 (:'seller_invoice'::uuid,:'store_id'::uuid,'D32-AUTH-SELLER-INVOICE','SALE',
  :'customer_id'::uuid,NOW(),12,0,12,:'seller_id'::uuid,'OPEN');

-- This restricted purchase stream event proves that a seller receives no
-- purchase metadata even though a real Change Log event exists.
SELECT public.log_change(
  :'store_id'::uuid,'purchases',:'purchase_event'::uuid,'INSERT',NULL,
  jsonb_build_object('id',:'purchase_event'::uuid,'store_id',:'store_id'::uuid,'purchase_number','D32-AUTH-HIDDEN')
);
NOTIFY pgrst, 'reload schema';
SQL

sleep 3

echo "Verifying every Flutter initial-snapshot PostgREST query against the applied schema..."
API_URL="$API_URL" ANON_KEY="$ANON_KEY" STORE_ID="$STORE" \
  SNAPSHOT_ROLE=owner OWNER_ACCESS_TOKEN="$OWNER_TOKEN" \
  python3 tests/verify-flutter-snapshot-postgrest.py
API_URL="$API_URL" ANON_KEY="$ANON_KEY" STORE_ID="$STORE" \
  SNAPSHOT_ROLE=seller SELLER_ACCESS_TOKEN="$SELLER_TOKEN" \
  python3 tests/verify-flutter-snapshot-postgrest.py

echo "Registering one owner device and one seller device through the real JWT RPC..."
OWNER_DEVICE_RESULT="$(rpc_call "${OWNER_TOKEN}" "register_sync_device" \
  "$(jq -nc --arg user "${OWNER_ID}" '{p_target_user_id:$user,p_device_name:"D3.2 Auth Owner Device",p_device_type:"DESKTOP"}')")"
SELLER_DEVICE_RESULT="$(rpc_call "${OWNER_TOKEN}" "register_sync_device" \
  "$(jq -nc --arg user "${SELLER_ID}" '{p_target_user_id:$user,p_device_name:"D3.2 Auth Seller Device",p_device_type:"PHONE"}')")"
OWNER_DEVICE_ID="$(jq -er '.device_id' <<<"${OWNER_DEVICE_RESULT}")"
OWNER_DEVICE_TOKEN="$(jq -er '.device_token' <<<"${OWNER_DEVICE_RESULT}")"
SELLER_DEVICE_ID="$(jq -er '.device_id' <<<"${SELLER_DEVICE_RESULT}")"
SELLER_DEVICE_TOKEN="$(jq -er '.device_token' <<<"${SELLER_DEVICE_RESULT}")"

echo "Verifying seller Pull is filtered to its own invoices..."
SELLER_PULL_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_device_token:$token}')"
SELLER_PAGE="$(rpc_call "${SELLER_TOKEN}" "get_unsynced_records_page" "${SELLER_PULL_ARGS}")"
[[ "$(jq -r '.event_count' <<<"${SELLER_PAGE}")" == "1" ]] || { echo "Seller Pull returned an unexpected event count: ${SELLER_PAGE}" >&2; exit 1; }
[[ "$(jq -r '.events[0].record_uuid' <<<"${SELLER_PAGE}")" == "${SELLER_INVOICE}" ]] || { echo "Seller Pull exposed the wrong invoice: ${SELLER_PAGE}" >&2; exit 1; }
if jq -e --arg owner "${OWNER_INVOICE}" '.events[] | select(.record_uuid == $owner)' <<<"${SELLER_PAGE}" >/dev/null; then
  echo "Seller Pull leaked the owner's invoice" >&2; exit 1
fi
SELLER_DELIVERY_ID="$(jq -er '.delivery_id' <<<"${SELLER_PAGE}")"
SELLER_RETRY="$(rpc_call "${SELLER_TOKEN}" "get_unsynced_records_page" "${SELLER_PULL_ARGS}")"
[[ "$(jq -r '.delivery_id' <<<"${SELLER_RETRY}")" == "${SELLER_DELIVERY_ID}" ]] || { echo "Pull retry did not return the same delivery ID" >&2; exit 1; }

echo "Verifying invalid, cross-device and valid ACK behavior with real JWTs..."
FAKE_ACK_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg delivery "d7000000-0000-4000-8000-000000000099" --arg token "${SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_delivery_id:$delivery,p_device_token:$token}')"
expect_rpc_error "ACK for a page never delivered" "${SELLER_TOKEN}" "acknowledge_sync_cursor" "${FAKE_ACK_ARGS}" "P0001"

CROSS_DEVICE_ACK_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${OWNER_DEVICE_ID}" --arg delivery "${SELLER_DELIVERY_ID}" --arg token "${OWNER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_delivery_id:$delivery,p_device_token:$token}')"
expect_rpc_error "another device ACKing seller page" "${OWNER_TOKEN}" "acknowledge_sync_cursor" "${CROSS_DEVICE_ACK_ARGS}" "P0001"

SELLER_ACK_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg delivery "${SELLER_DELIVERY_ID}" --arg token "${SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_delivery_id:$delivery,p_device_token:$token}')"
rpc_call "${SELLER_TOKEN}" "acknowledge_sync_cursor" "${SELLER_ACK_ARGS}" >/dev/null
rpc_call "${SELLER_TOKEN}" "acknowledge_sync_cursor" "${SELLER_ACK_ARGS}" >/dev/null

echo "Verifying owner Pull sees all store invoices and restricted purchase events..."
OWNER_INVOICE_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${OWNER_DEVICE_ID}" --arg token "${OWNER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_device_token:$token}')"
OWNER_INVOICE_PAGE="$(rpc_call "${OWNER_TOKEN}" "get_unsynced_records_page" "${OWNER_INVOICE_ARGS}")"
[[ "$(jq -r '.event_count' <<<"${OWNER_INVOICE_PAGE}")" == "2" ]] || { echo "Owner Pull did not return both invoices: ${OWNER_INVOICE_PAGE}" >&2; exit 1; }
OWNER_INVOICE_ACK="$(jq -nc --arg store "${STORE}" --arg device "${OWNER_DEVICE_ID}" --arg delivery "$(jq -r '.delivery_id' <<<"${OWNER_INVOICE_PAGE}")" --arg token "${OWNER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_delivery_id:$delivery,p_device_token:$token}')"
rpc_call "${OWNER_TOKEN}" "acknowledge_sync_cursor" "${OWNER_INVOICE_ACK}" >/dev/null

SELLER_PURCHASE_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"purchases",p_device_token:$token}')"
SELLER_PURCHASE_PAGE="$(rpc_call "${SELLER_TOKEN}" "get_unsynced_records_page" "${SELLER_PURCHASE_ARGS}")"
[[ "$(jq -r '.event_count' <<<"${SELLER_PURCHASE_PAGE}")" == "0" && "$(jq -r '.delivery_id' <<<"${SELLER_PURCHASE_PAGE}")" == "null" && "$(jq -r '.has_more' <<<"${SELLER_PURCHASE_PAGE}")" == "false" ]] || { echo "Seller Pull leaked restricted purchase metadata: ${SELLER_PURCHASE_PAGE}" >&2; exit 1; }

OWNER_PURCHASE_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${OWNER_DEVICE_ID}" --arg token "${OWNER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"purchases",p_device_token:$token}')"
OWNER_PURCHASE_PAGE="$(rpc_call "${OWNER_TOKEN}" "get_unsynced_records_page" "${OWNER_PURCHASE_ARGS}")"
[[ "$(jq -r '.event_count' <<<"${OWNER_PURCHASE_PAGE}")" == "1" ]] || { echo "Owner could not Pull store purchase event: ${OWNER_PURCHASE_PAGE}" >&2; exit 1; }
OWNER_PURCHASE_ACK="$(jq -nc --arg store "${STORE}" --arg device "${OWNER_DEVICE_ID}" --arg delivery "$(jq -r '.delivery_id' <<<"${OWNER_PURCHASE_PAGE}")" --arg token "${OWNER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"purchases",p_delivery_id:$delivery,p_device_token:$token}')"
rpc_call "${OWNER_TOKEN}" "acknowledge_sync_cursor" "${OWNER_PURCHASE_ACK}" >/dev/null

echo "Testing inventory count lifecycle with real owner/seller JWTs..."
COUNT_PRODUCT="d8000000-0000-4000-8000-000000000001"
COUNT_SESSION="d8000000-0000-4000-8000-000000000002"
COUNT_LOCATION="$(psql "$DB_URL" -Atqc "SELECT id FROM public.locations WHERE store_id = '$STORE'::uuid AND code = 'main' AND is_active")"
[[ -n "$COUNT_LOCATION" ]] || { echo "Missing active count warehouse" >&2; exit 1; }
psql "$DB_URL" -v ON_ERROR_STOP=1 -v store_id="$STORE" -v product_id="$COUNT_PRODUCT" <<'SQL'
INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active)
VALUES (:'product_id'::uuid,:'store_id'::uuid,'D3.2 Auth Count Product','pcs',0,0,TRUE);
SQL
CREATE_ARGS="$(jq -nc --arg store "$STORE" --arg id "$COUNT_SESSION" --arg loc "$COUNT_LOCATION" --arg dev "$OWNER_DEVICE_ID" --arg tok "$OWNER_DEVICE_TOKEN" --arg prod "$COUNT_PRODUCT" '{p_store_id:$store,p_operation_id:"d8000000-0000-4000-8000-000000000003",p_payload:{id:$id,location_id:$loc,count_mode:"PARTIAL",count_number:"D32-AUTH-COUNT-001",device_id:$dev,device_token:$tok,product_ids:[$prod]}}')"
CREATE_RESULT="$(rpc_call "$OWNER_TOKEN" "create_inventory_count_session" "$CREATE_ARGS")"
[[ "$(jq -r '.status' <<<"$CREATE_RESULT")" == "COUNTING" ]] || { echo "Owner count creation failed: $CREATE_RESULT" >&2; exit 1; }
COUNT_ITEM="$(psql "$DB_URL" -Atqc "SELECT id FROM public.stock_count_items WHERE session_id = '$COUNT_SESSION'::uuid AND store_id = '$STORE'::uuid")"
RECORD_ARGS="$(jq -nc --arg store "$STORE" --arg sess "$COUNT_SESSION" --arg item "$COUNT_ITEM" --arg dev "$OWNER_DEVICE_ID" --arg tok "$OWNER_DEVICE_TOKEN" '{p_store_id:$store,p_operation_id:"d8000000-0000-4000-8000-000000000004",p_payload:{session_id:$sess,item_id:$item,counted_quantity:0,device_id:$dev,device_token:$tok}}')"
rpc_call "$OWNER_TOKEN" "record_inventory_count" "$RECORD_ARGS" >/dev/null
SUBMIT_ARGS="$(jq -nc --arg store "$STORE" --arg sess "$COUNT_SESSION" --arg dev "$OWNER_DEVICE_ID" --arg tok "$OWNER_DEVICE_TOKEN" '{p_store_id:$store,p_operation_id:"d8000000-0000-4000-8000-000000000005",p_payload:{session_id:$sess,device_id:$dev,device_token:$tok}}')"
SUBMIT_RESULT="$(rpc_call "$OWNER_TOKEN" "submit_inventory_count_session" "$SUBMIT_ARGS")"
[[ "$(jq -r '.status' <<<"$SUBMIT_RESULT")" == "SUBMITTED" ]] || { echo "Count submission failed: $SUBMIT_RESULT" >&2; exit 1; }
APPROVE_ARGS="$(jq -nc --arg store "$STORE" --arg sess "$COUNT_SESSION" --arg dev "$OWNER_DEVICE_ID" --arg tok "$OWNER_DEVICE_TOKEN" '{p_store_id:$store,p_operation_id:"d8000000-0000-4000-8000-000000000006",p_payload:{session_id:$sess,device_id:$dev,device_token:$tok}}')"
APPROVE_RESULT="$(rpc_call "$OWNER_TOKEN" "approve_inventory_count_session" "$APPROVE_ARGS")"
[[ "$(jq -r '.status' <<<"$APPROVE_RESULT")" == "APPROVED" ]] || { echo "Count approval failed: $APPROVE_RESULT" >&2; exit 1; }
OWNER_COUNT_ARGS="$(jq -nc --arg store "$STORE" --arg dev "$OWNER_DEVICE_ID" --arg tok "$OWNER_DEVICE_TOKEN" '{p_store_id:$store,p_device_id:$dev,p_table_name:"stock_count_sessions",p_device_token:$tok}')"
[[ "$(jq -r '.p_table_name' <<<"$OWNER_COUNT_ARGS")" == "stock_count_sessions" ]] || { echo "Malformed owner count Pull arguments: $OWNER_COUNT_ARGS" >&2; exit 1; }
RUNTIME_PULL_DEF="$(psql "$DB_URL" -Atqc "SELECT pg_get_functiondef('public.get_unsynced_records_page(uuid,text,text,text)'::regprocedure)")"
grep -Fq "'stock_count_sessions'" <<<"$RUNTIME_PULL_DEF" || { echo "Runtime get_unsynced_records_page definition does not allow stock_count_sessions" >&2; printf '%s\\n' "$RUNTIME_PULL_DEF" >&2; exit 1; }
echo "Owner inventory-count Pull arguments and runtime allowlist verified."
OWNER_COUNT_PAGE="$(rpc_call "$OWNER_TOKEN" "get_unsynced_records_page" "$OWNER_COUNT_ARGS")"
[[ "$(jq -r '.event_count' <<<"$OWNER_COUNT_PAGE")" -ge 1 ]] && jq -e --arg session "$COUNT_SESSION" '.events | any(.[]; .record_uuid == $session)' <<<"$OWNER_COUNT_PAGE" >/dev/null || { echo "Owner count Pull failed: $OWNER_COUNT_PAGE" >&2; exit 1; }
SELLER_COUNT_ARGS="$(jq -nc --arg store "$STORE" --arg dev "$SELLER_DEVICE_ID" --arg tok "$SELLER_DEVICE_TOKEN" '{p_store_id:$store,p_device_id:$dev,p_table_name:"stock_count_sessions",p_device_token:$tok}')"
SELLER_COUNT_PAGE="$(rpc_call "$SELLER_TOKEN" "get_unsynced_records_page" "$SELLER_COUNT_ARGS")"
[[ "$(jq -r '.event_count' <<<"$SELLER_COUNT_PAGE")" == "0" ]] || { echo "Seller Pull leaked inventory count data: $SELLER_COUNT_PAGE" >&2; exit 1; }
SELLER_CREATE_ARGS="$(jq -nc --arg store "$STORE" --arg id "d8000000-0000-4000-8000-000000000007" --arg loc "$COUNT_LOCATION" --arg dev "$SELLER_DEVICE_ID" --arg tok "$SELLER_DEVICE_TOKEN" --arg prod "$COUNT_PRODUCT" '{p_store_id:$store,p_operation_id:"d8000000-0000-4000-8000-000000000008",p_payload:{id:$id,location_id:$loc,count_mode:"PARTIAL",count_number:"D32-AUTH-SELLER-DENIED",device_id:$dev,device_token:$tok,product_ids:[$prod]}}')"
expect_rpc_error "seller inventory count creation" "$SELLER_TOKEN" "create_inventory_count_session" "$SELLER_CREATE_ARGS" "42501"

echo "Verifying canonical Tombstone DELETE envelope and credential rotation..."
SOFT_DELETE_ARGS="$(jq -nc --arg record "${CATEGORY_ID}" --arg store "${STORE}" --arg user "${OWNER_ID}" '{p_table_name:"categories",p_record_uuid:$record,p_store_id:$store,p_deleted_by:$user}')"
rpc_call "${OWNER_TOKEN}" "soft_delete_record" "${SOFT_DELETE_ARGS}" >/dev/null

TOMBSTONE_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"tombstones",p_device_token:$token}')"
TOMBSTONE_PAGE="$(rpc_call "${SELLER_TOKEN}" "get_unsynced_records_page" "${TOMBSTONE_ARGS}")"
[[ "$(jq -r '.event_count' <<<"${TOMBSTONE_PAGE}")" == "1" ]] || { echo "Seller did not receive the Tombstone: ${TOMBSTONE_PAGE}" >&2; exit 1; }
[[ "$(jq -r '.events[0].event_type' <<<"${TOMBSTONE_PAGE}")" == "DELETE" \
   && "$(jq -r '.events[0].table_name' <<<"${TOMBSTONE_PAGE}")" == "categories" \
   && "$(jq -r '.events[0].record_uuid' <<<"${TOMBSTONE_PAGE}")" == "${CATEGORY_ID}" \
   && "$(jq -r '.events[0].tombstone_id' <<<"${TOMBSTONE_PAGE}")" != "${CATEGORY_ID}" ]] || {
  echo "Canonical Tombstone event envelope is invalid: ${TOMBSTONE_PAGE}" >&2; exit 1;
}
OLD_TOMBSTONE_DELIVERY="$(jq -er '.delivery_id' <<<"${TOMBSTONE_PAGE}")"

ROTATE_ARGS="$(jq -nc --arg device "${SELLER_DEVICE_ID}" '{p_device_id:$device}')"
ROTATE_RESULT="$(rpc_call "${OWNER_TOKEN}" "rotate_sync_device_credential" "${ROTATE_ARGS}")"
NEW_SELLER_DEVICE_TOKEN="$(jq -er '.device_token' <<<"${ROTATE_RESULT}")"

expect_rpc_error "old device token after rotation" "${SELLER_TOKEN}" "get_unsynced_records_page" \
  "$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"tombstones",p_device_token:$token}')" "P0001"
expect_rpc_error "ACK page issued under previous credential version" "${SELLER_TOKEN}" "acknowledge_sync_cursor" \
  "$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg delivery "${OLD_TOMBSTONE_DELIVERY}" --arg token "${NEW_SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"tombstones",p_delivery_id:$delivery,p_device_token:$token}')" "P0001"

NEW_TOMBSTONE_PAGE="$(rpc_call "${SELLER_TOKEN}" "get_unsynced_records_page" \
  "$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${NEW_SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"tombstones",p_device_token:$token}')")"
[[ "$(jq -r '.events[0].record_uuid' <<<"${NEW_TOMBSTONE_PAGE}")" == "${CATEGORY_ID}" ]] || { echo "Rotated device could not retry Tombstone page" >&2; exit 1; }
NEW_TOMBSTONE_ACK="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg delivery "$(jq -r '.delivery_id' <<<"${NEW_TOMBSTONE_PAGE}")" --arg token "${NEW_SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"tombstones",p_delivery_id:$delivery,p_device_token:$token}')"
rpc_call "${SELLER_TOKEN}" "acknowledge_sync_cursor" "${NEW_TOMBSTONE_ACK}" >/dev/null

# Keep one valid Outbox operation pending so revocation is tested against
# both Push creation and application of an operation created before revocation.
PUSH_RECORD_ID="d9000000-0000-4000-8000-000000000001"
PUSH_OPERATION_ID="d9000000-0000-4000-8000-000000000002"
PUSH_ARGS="$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${NEW_SELLER_DEVICE_TOKEN}" --arg record "${PUSH_RECORD_ID}" --arg operation "${PUSH_OPERATION_ID}" '{p_store_id:$store,p_device_id:$device,p_table_name:"customers",p_operation:"INSERT",p_record_uuid:$record,p_idempotency_key:$operation,p_record_json:{id:$record,store_id:$store,code:"D32-REVOKED-PUSH-CUSTOMER",name:"D3.2 Revoked Push Customer",is_active:true},p_device_token:$token}')"
PUSH_OUTBOX_ID="$(rpc_call "${SELLER_TOKEN}" "create_outbox_entry" "${PUSH_ARGS}" | jq -er '.')"

REVOKE_ARGS="$(jq -nc --arg device "${SELLER_DEVICE_ID}" '{p_device_id:$device}')"
rpc_call "${OWNER_TOKEN}" "revoke_sync_device" "${REVOKE_ARGS}" >/dev/null
expect_rpc_error "revoked device credential" "${SELLER_TOKEN}" "get_unsynced_records_page" \
  "$(jq -nc --arg store "${STORE}" --arg device "${SELLER_DEVICE_ID}" --arg token "${NEW_SELLER_DEVICE_TOKEN}" '{p_store_id:$store,p_device_id:$device,p_table_name:"tombstones",p_device_token:$token}')" "P0001"
expect_rpc_error "revoked device ACK" "${SELLER_TOKEN}" "acknowledge_sync_cursor" "${NEW_TOMBSTONE_ACK}" "P0001"
expect_rpc_error "revoked device Push creation" "${SELLER_TOKEN}" "create_outbox_entry" "${PUSH_ARGS}" "P0001"
APPLY_REVOKED_ARGS="$(jq -nc --arg outbox "${PUSH_OUTBOX_ID}" --arg device "${SELLER_DEVICE_ID}" --arg token "${NEW_SELLER_DEVICE_TOKEN}" '{p_outbox_id:$outbox,p_device_id:$device,p_device_token:$token}')"
expect_rpc_error "revoked device pending Outbox apply" "${SELLER_TOKEN}" "apply_outbox_operation" "${APPLY_REVOKED_ARGS}" "P0001"

echo "PASS: real Supabase Auth/PostgREST owner/seller Pull, device credentials, delivery ACK, Tombstones and inventory count lifecycle/authorization"
