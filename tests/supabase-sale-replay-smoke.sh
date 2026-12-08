#!/usr/bin/env bash
set -euo pipefail
set +x

: "\${API_URL:?API_URL is required}"
: "\${DB_URL:?DB_URL is required}"
: "\${ANON_KEY:?ANON_KEY is required}"
: "\${SERVICE_ROLE_KEY:?SERVICE_ROLE_KEY is required}"

API_HOST="\${API_URL#*://}"
API_HOST="\${API_HOST%%[:/]*}"
DB_AUTHORITY="\${DB_URL#*://}"
DB_AUTHORITY="\${DB_AUTHORITY#*@}"
DB_HOST="\${DB_AUTHORITY%%[:/]*}"
if [[ "\${API_URL}" != http://* ||
      ( "\${API_HOST}" != 127.0.0.1 && "\${API_HOST}" != localhost ) ||
      ( "\${DB_HOST}" != 127.0.0.1 && "\${DB_HOST}" != localhost ) ]]; then
  echo "Refusing to run sale-replay smoke against a non-local Supabase project." >&2
  exit 2
fi

PASSWORD='AtackPlus-Replay-2026!'
STORE='e1000000-0000-4000-8000-000000000001'
OWNER_ID='e3000000-0000-4000-8000-000000000001'
SELLER_ID='e3000000-0000-4000-8000-000000000002'
CUSTOMER_ID='e4000000-0000-4000-8000-000000000001'
PRODUCT_ID='e4000000-0000-4000-8000-000000000002'
INVOICE_ID='e5000000-0000-4000-8000-000000000001'
OPERATION_ID='e6000000-0000-4000-8000-000000000001'
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

create_identity() {
  local label="$1" email create_response auth_user_id signin_response
  email="sale-replay-\${GITHUB_RUN_ID:-local}-\${label}@example.test"
  create_response="$(curl --fail-with-body --silent --show-error \
    -X POST "\${API_URL}/auth/v1/admin/users" \
    -H "apikey: \${ANON_KEY}" \
    -H "Authorization: Bearer \${SERVICE_ROLE_KEY}" \
    -H "Content-Type: application/json" \
    --data "$(jq -nc --arg email "$email" --arg password "$PASSWORD" \
      '{email:$email,password:$password,email_confirm:true}')")"
  auth_user_id="$(jq -er '.id' <<<"\${create_response}")"
  signin_response="$(curl --fail-with-body --silent --show-error \
    -X POST "\${API_URL}/auth/v1/token?grant_type=password" \
    -H "apikey: \${ANON_KEY}" \
    -H "Content-Type: application/json" \
    --data "$(jq -nc --arg email "$email" --arg password "$PASSWORD" \
      '{email:$email,password:$password}')")"
  jq -nc --arg user_id "$auth_user_id" \
    --arg access_token "$(jq -er '.access_token' <<<"\${signin_response}")" \
    '{user:{id:$user_id},access_token:$access_token}'
}

rpc_call() {
  local token="$1" function_name="$2" payload="$3" status body
  status="$(curl --silent --show-error -o "$tmpdir/rpc.json" -w '%{http_code}' \
    -X POST "\${API_URL}/rest/v1/rpc/\${function_name}" \
    -H "apikey: \${ANON_KEY}" \
    -H "Authorization: Bearer \${token}" \
    -H "Content-Type: application/json" \
    --data "\${payload}")"
  body="$(cat "$tmpdir/rpc.json")"
  if [[ ! "\${status}" =~ ^2 ]]; then
    echo "RPC \${function_name} failed with HTTP \${status}: \${body}" >&2
    return 1
  fi
  printf '%s' "\${body}"
}

echo "Creating real Supabase Auth identities..."
OWNER_RESPONSE="$(create_identity owner)"
SELLER_RESPONSE="$(create_identity seller)"
OWNER_AUTH_ID="$(jq -er '.user.id' <<<"\${OWNER_RESPONSE}")"
OWNER_TOKEN="$(jq -er '.access_token' <<<"\${OWNER_RESPONSE}")"
SELLER_AUTH_ID="$(jq -er '.user.id' <<<"\${SELLER_RESPONSE}")"
SELLER_TOKEN="$(jq -er '.access_token' <<<"\${SELLER_RESPONSE}")"

echo "Seeding an isolated store, owner, seller, customer and owner-priced product..."
psql "\${DB_URL}" -v ON_ERROR_STOP=1 \
  -v store_id="\${STORE}" -v owner_id="\${OWNER_ID}" -v owner_auth="\${OWNER_AUTH_ID}" \
  -v seller_id="\${SELLER_ID}" -v seller_auth="\${SELLER_AUTH_ID}" \
  -v customer_id="\${CUSTOMER_ID}" -v product_id="\${PRODUCT_ID}" <<'SQL'
INSERT INTO public.stores(id,name)
VALUES (:'store_id'::uuid,'Sale replay smoke store');

INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
VALUES
 (:'owner_id'::uuid,:'owner_auth'::uuid,:'store_id'::uuid,'sale-replay-owner','Sale Replay Owner',TRUE),
 (:'seller_id'::uuid,:'seller_auth'::uuid,:'store_id'::uuid,'sale-replay-seller','Sale Replay Seller',TRUE);

INSERT INTO public.user_roles(user_id,role_id)
VALUES (:'owner_id'::uuid,'owner'),(:'seller_id'::uuid,'cashier');

INSERT INTO public.customers(id,store_id,code,name,current_debt,credit_balance,is_active)
VALUES (:'customer_id'::uuid,:'store_id'::uuid,'SALE-REPLAY-CUSTOMER','Sale Replay Customer',0,0,TRUE);

INSERT INTO public.products(
 id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active
) VALUES (
 :'product_id'::uuid,:'store_id'::uuid,'Sale Replay Product','pcs',4,7,TRUE
);

INSERT INTO public.stock(id,product_id,location_id,quantity,reserved_quantity)
SELECT gen_random_uuid(), :'product_id'::uuid, l.id, 10, 0
FROM public.locations l
WHERE l.store_id=:'store_id'::uuid AND l.code='main' AND l.is_active;

DO $seed_check$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.stock s
    JOIN public.locations l ON l.id=s.location_id
    WHERE s.product_id='e4000000-0000-4000-8000-000000000002'::uuid
      AND l.code='main' AND s.quantity=10
  ) THEN
    RAISE EXCEPTION 'Could not seed the expected main-location stock';
  END IF;
END;
$seed_check$;

NOTIFY pgrst, 'reload schema';
SQL
sleep 3

echo "Registering seller device through the real owner JWT..."
SELLER_DEVICE_RESULT="$(rpc_call "\${OWNER_TOKEN}" register_sync_device \
  "$(jq -nc --arg user "\${SELLER_ID}" \
    '{p_target_user_id:$user,p_device_name:"Sale Replay Seller Device",p_device_type:"PHONE"}')")"
SELLER_DEVICE_ID="$(jq -er '.device_id' <<<"\${SELLER_DEVICE_RESULT}")"
SELLER_DEVICE_TOKEN="$(jq -er '.device_token' <<<"\${SELLER_DEVICE_RESULT}")"

SALE_ARGS="$(jq -nc \
  --arg store "\${STORE}" --arg operation "\${OPERATION_ID}" \
  --arg invoice "\${INVOICE_ID}" --arg customer "\${CUSTOMER_ID}" \
  --arg product "\${PRODUCT_ID}" --arg device "\${SELLER_DEVICE_ID}" \
  --arg device_token "\${SELLER_DEVICE_TOKEN}" \
  '{
    p_store_id:$store,
    p_operation_id:$operation,
    p_payload:{
      id:$invoice,
      invoice_number:"SALE-REPLAY-001",
      customer_id:$customer,
      paid_amount:7,
      payment_method:"CASH",
      items:[{
        product_id:$product,
        quantity:2,
        unit_id:"pcs",
        unit_price:7,
        discount_amount:0
      }]
    },
    p_device_id:$device,
    p_device_token:$device_token
  }')"

echo "Seller submits the sale once using a real Auth JWT and registered device..."
FIRST_RESULT="$(rpc_call "\${SELLER_TOKEN}" process_sale_invoice "\${SALE_ARGS}")"
[[ "$(jq -r '.success // false' <<<"\${FIRST_RESULT}")" == "true" ]] || {
  echo "First sale push did not return success: \${FIRST_RESULT}" >&2
  exit 1
}
[[ "$(jq -r '.replayed // true' <<<"\${FIRST_RESULT}")" == "false" ]] || {
  echo "First sale push was unexpectedly treated as a replay: \${FIRST_RESULT}" >&2
  exit 1
}

echo "Checking the first sale's accounting, payment, allocation and inventory effects..."
psql "\${DB_URL}" -v ON_ERROR_STOP=1 <<'SQL'
DO $check$
DECLARE
  v_inv UUID := 'e5000000-0000-4000-8000-000000000001';
  v_store UUID := 'e1000000-0000-4000-8000-000000000001';
  v_cust UUID := 'e4000000-0000-4000-8000-000000000001';
  v_revenue NUMERIC;
  v_cogs NUMERIC;
  v_journals INTEGER;
  v_total_sales NUMERIC;
BEGIN
  IF (SELECT remaining_amount FROM public.invoices WHERE id=v_inv) IS DISTINCT FROM 7::numeric THEN
    RAISE EXCEPTION 'Credit sale remaining amount is wrong';
  END IF;
  IF (SELECT paid_amount FROM public.invoices WHERE id=v_inv) IS DISTINCT FROM 7::numeric THEN
    RAISE EXCEPTION 'Sale paid amount is wrong';
  END IF;
  IF (SELECT quantity FROM public.stock
      WHERE product_id='e4000000-0000-4000-8000-000000000002'::uuid
        AND location_id=(SELECT id FROM public.locations WHERE store_id=v_store AND code='main'))
     IS DISTINCT FROM 8::numeric THEN
    RAISE EXCEPTION 'Sale stock decrement is wrong';
  END IF;
  IF (SELECT current_debt FROM public.customers WHERE id=v_cust) IS DISTINCT FROM 7::numeric THEN
    RAISE EXCEPTION 'Customer debt is wrong';
  END IF;

  SELECT count(*) INTO v_journals
    FROM public.journal_entries
   WHERE store_id=v_store AND source_type='SALE' AND source_id=v_inv;
  IF v_journals < 1 THEN
    RAISE EXCEPTION 'No journal entry is linked to the sale';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.journal_entries
     WHERE store_id=v_store AND source_type='SALE' AND source_id=v_inv
       AND total_debit IS DISTINCT FROM total_credit
  ) THEN
    RAISE EXCEPTION 'Sale journal is not balanced';
  END IF;

  SELECT
    COALESCE(SUM(gl.amount) FILTER (
      WHERE coa.account_code='4000' AND gl.entry_type='CREDIT'
    ),0),
    COALESCE(SUM(gl.amount) FILTER (
      WHERE coa.account_code='5000' AND gl.entry_type='DEBIT'
    ),0)
    INTO v_revenue,v_cogs
    FROM public.journal_entries je
    JOIN public.general_ledger gl ON gl.journal_entry_id=je.id
    JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
   WHERE je.store_id=v_store AND je.source_type='SALE' AND je.source_id=v_inv;
  IF v_revenue IS DISTINCT FROM 14::numeric OR v_cogs IS DISTINCT FROM 8::numeric THEN
    RAISE EXCEPTION 'Sale revenue/COGS mismatch: % / %',v_revenue,v_cogs;
  END IF;

  IF (SELECT count(*) FROM public.customer_payments WHERE customer_id=v_cust) <> 1
     OR (SELECT COALESCE(SUM(amount),0) FROM public.customer_payments WHERE customer_id=v_cust) <> 7 THEN
    RAISE EXCEPTION 'Sale payment missing or duplicated';
  END IF;
  IF (SELECT count(*) FROM public.payment_allocations WHERE invoice_id=v_inv) <> 1
     OR (SELECT COALESCE(SUM(allocated_amount),0) FROM public.payment_allocations WHERE invoice_id=v_inv) <> 7 THEN
    RAISE EXCEPTION 'Payment allocation missing or duplicated';
  END IF;

  IF (SELECT count(*) FROM public.customer_ledgers WHERE customer_id=v_cust) <> 2
     OR (SELECT COALESCE(SUM(amount),0) FROM public.customer_ledgers WHERE customer_id=v_cust) <> 7 THEN
    RAISE EXCEPTION 'Customer ledger sale/payment entries are missing or duplicated';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema='public' AND table_name='customers' AND column_name='total_sales'
  ) THEN
    EXECUTE 'SELECT total_sales FROM public.customers WHERE id=$1'
      INTO v_total_sales USING v_cust;
    IF v_total_sales IS DISTINCT FROM 14::numeric THEN
      RAISE EXCEPTION 'Customer total_sales mismatch: %',v_total_sales;
    END IF;
  END IF;
END;
$check$;
SQL

snapshot_counts() {
  psql "\${DB_URL}" -Atc "SELECT
    (SELECT count(*) FROM public.invoices WHERE id='\${INVOICE_ID}'),
    (SELECT count(*) FROM public.stock_movements WHERE reference_id::text='\${INVOICE_ID}'),
    (SELECT count(*) FROM public.customer_ledgers WHERE customer_id='\${CUSTOMER_ID}'),
    (SELECT quantity FROM public.stock WHERE product_id='\${PRODUCT_ID}'),
    (SELECT current_debt FROM public.customers WHERE id='\${CUSTOMER_ID}'),
    (SELECT count(*) FROM public.customer_payments WHERE customer_id='\${CUSTOMER_ID}'),
    (SELECT COALESCE(SUM(amount),0) FROM public.customer_payments WHERE customer_id='\${CUSTOMER_ID}'),
    (SELECT count(*) FROM public.payment_allocations WHERE invoice_id='\${INVOICE_ID}'),
    (SELECT COALESCE(SUM(allocated_amount),0) FROM public.payment_allocations WHERE invoice_id='\${INVOICE_ID}'),
    (SELECT count(*) FROM public.journal_entries
      WHERE store_id='\${STORE}' AND source_type='SALE' AND source_id::text='\${INVOICE_ID}'),
    (SELECT count(*) FROM public.general_ledger gl
      JOIN public.journal_entries je ON je.id=gl.journal_entry_id
      WHERE je.store_id='\${STORE}' AND je.source_type='SALE' AND je.source_id::text='\${INVOICE_ID}')"
}

HAS_TOTAL_SALES="$(psql "\${DB_URL}" -Atc "SELECT count(*) FROM information_schema.columns
  WHERE table_schema='public' AND table_name='customers' AND column_name='total_sales'")"
if [[ "\${HAS_TOTAL_SALES}" == "1" ]]; then
  BEFORE="$(snapshot_counts),$(psql "\${DB_URL}" -Atc "SELECT total_sales FROM public.customers WHERE id='\${CUSTOMER_ID}'")"
else
  BEFORE="$(snapshot_counts)"
fi

echo "Replaying the SAME operation_id with the SAME payload..."
REPLAY_RESULT="$(rpc_call "\${SELLER_TOKEN}" process_sale_invoice "\${SALE_ARGS}")"
[[ "$(jq -r '.success // false' <<<"\${REPLAY_RESULT}")" == "true" &&
   "$(jq -r '.replayed // false' <<<"\${REPLAY_RESULT}")" == "true" ]] || {
  echo "Exact replay was not acknowledged as idempotent: \${REPLAY_RESULT}" >&2
  exit 1
}

if [[ "\${HAS_TOTAL_SALES}" == "1" ]]; then
  AFTER="$(snapshot_counts),$(psql "\${DB_URL}" -Atc "SELECT total_sales FROM public.customers WHERE id='\${CUSTOMER_ID}'")"
else
  AFTER="$(snapshot_counts)"
fi
[[ "\${BEFORE}" == "\${AFTER}" ]] || {
  echo "Replay duplicated or changed financial/inventory effects: before=\${BEFORE} after=\${AFTER}" >&2
  exit 1
}

echo "Reusing the operation_id with a DIFFERENT payload must fail with SQLSTATE 23505..."
MUTATED_ARGS="$(jq -c '.p_payload.items[0].quantity = 3' <<<"\${SALE_ARGS}")"
MUTATED_STATUS="$(curl --silent --show-error -o "$tmpdir/mutated.json" -w '%{http_code}' \
  -X POST "\${API_URL}/rest/v1/rpc/process_sale_invoice" \
  -H "apikey: \${ANON_KEY}" \
  -H "Authorization: Bearer \${SELLER_TOKEN}" \
  -H "Content-Type: application/json" \
  --data "\${MUTATED_ARGS}")"
MUTATED_CODE="$(jq -r '.code // empty' "$tmpdir/mutated.json")"
if [[ "\${MUTATED_STATUS}" =~ ^2 ]] || [[ "\${MUTATED_CODE}" != "23505" ]]; then
  echo "Payload-mismatched replay was not rejected with SQLSTATE 23505: HTTP \${MUTATED_STATUS}, code \${MUTATED_CODE}, body $(cat "$tmpdir/mutated.json")" >&2
  exit 1
fi

if [[ "\${HAS_TOTAL_SALES}" == "1" ]]; then
  AFTER="$(snapshot_counts),$(psql "\${DB_URL}" -Atc "SELECT total_sales FROM public.customers WHERE id='\${CUSTOMER_ID}'")"
else
  AFTER="$(snapshot_counts)"
fi
[[ "\${BEFORE}" == "\${AFTER}" ]] || {
  echo "Rejected mismatched replay changed financial/inventory effects: before=\${BEFORE} after=\${AFTER}" >&2
  exit 1
}

echo "Owner Pull must surface the seller invoice..."
OWNER_DEVICE_RESULT="$(rpc_call "\${OWNER_TOKEN}" register_sync_device \
  "$(jq -nc --arg user "\${OWNER_ID}" \
    '{p_target_user_id:$user,p_device_name:"Sale Replay Owner Device",p_device_type:"DESKTOP"}')")"
OWNER_DEVICE_ID="$(jq -er '.device_id' <<<"\${OWNER_DEVICE_RESULT}")"
OWNER_DEVICE_TOKEN="$(jq -er '.device_token' <<<"\${OWNER_DEVICE_RESULT}")"
OWNER_PULL_ARGS="$(jq -nc --arg store "\${STORE}" --arg device "\${OWNER_DEVICE_ID}" \
  --arg token "\${OWNER_DEVICE_TOKEN}" \
  '{p_store_id:$store,p_device_id:$device,p_table_name:"invoices",p_device_token:$token}')"
OWNER_PAGE="$(rpc_call "\${OWNER_TOKEN}" get_unsynced_records_page "\${OWNER_PULL_ARGS}")"
jq -e --arg invoice "\${INVOICE_ID}" \
  '.events | any(.[]; .record_uuid == $invoice)' <<<"\${OWNER_PAGE}" >/dev/null || {
  echo "Owner Pull did not include the seller invoice: \${OWNER_PAGE}" >&2
  exit 1
}

echo "PASS: real-Auth seller sale, exact replay idempotency, payload mismatch rejection, balanced and populated sale journal, payment/allocation/debt, stock, and owner visibility"
