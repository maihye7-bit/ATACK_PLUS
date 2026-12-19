#!/usr/bin/env bash
# Phase A / C3 two-session concurrency regression.
#
# Two registered devices of the same store send the same commercial intent
# offline. The sessions meet at an advisory barrier, then call the device-bound
# RPC at the same time. Exactly one operation must commit; the other must get a
# recorded conflict that names its own operation and its own device.
#
# Case 1: last-unit sale -> one sale applies, one INVENTORY conflict.
# Case 2: two customer payments -> one payment applies, one CUSTOMER_DEBT
#         conflict on the customer row, no INVOICE conflict.
set -euo pipefail

: "${PGPASSWORD:?PGPASSWORD must be set}"
PSQL=(psql -h localhost -U postgres -d atack_plus_test -v ON_ERROR_STOP=1)
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

uuid() {
  "${PSQL[@]}" -X -qAt -c 'SELECT gen_random_uuid()'
}

STORE="$(uuid)"
OWNER="$(uuid)"
OWNER_AUTH="$(uuid)"
SELLER="$(uuid)"
SELLER_AUTH="$(uuid)"
DEV_A="$(uuid)"
DEV_B="$(uuid)"
PRODUCT="$(uuid)"
PRODUCT2="$(uuid)"
CUSTOMER="$(uuid)"
INVOICE="$(uuid)"

TOKEN_A="$(printf 'a%.0s' {1..64})"
TOKEN_B="$(printf 'b%.0s' {1..64})"

"${PSQL[@]}" >/dev/null <<SQL
INSERT INTO public.stores(id, name) VALUES ('$STORE', 'C3 Concurrency Store');

INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, is_active) VALUES
  ('$OWNER', '$OWNER_AUTH', '$STORE', 'c3_conc_owner', 'C3 Concurrency Owner', TRUE),
  ('$SELLER', '$SELLER_AUTH', '$STORE', 'c3_conc_seller', 'C3 Concurrency Seller', TRUE);

INSERT INTO public.user_roles(user_id, role_id) VALUES
  ('$OWNER', 'owner'), ('$SELLER', 'cashier');

INSERT INTO public.devices(id, store_id, device_name, device_type, is_online) VALUES
  ('$DEV_A', '$STORE', 'C3 Device A', 'PHONE', FALSE),
  ('$DEV_B', '$STORE', 'C3 Device B', 'PHONE', FALSE);

INSERT INTO public.device_credentials(
  device_id, store_id, user_id, registered_by, token_hash, credential_version, issued_at
) VALUES
  ('$DEV_A', '$STORE', '$SELLER', '$OWNER',
   encode(public.atack_digest(convert_to('$TOKEN_A', 'UTF8'), 'sha256'), 'hex'), 1, NOW()),
  ('$DEV_B', '$STORE', '$SELLER', '$OWNER',
   encode(public.atack_digest(convert_to('$TOKEN_B', 'UTF8'), 'sha256'), 'hex'), 1, NOW());

INSERT INTO public.products(id, store_id, name, primary_unit_id, cost_price, default_sale_price, is_active) VALUES
  ('$PRODUCT', '$STORE', 'C3 Last Unit Product', 'pcs', 10, 100, TRUE),
  ('$PRODUCT2', '$STORE', 'C3 Payment Product', 'pcs', 10, 100, TRUE);
SQL

LOCATION="$("${PSQL[@]}" -X -qAt -c "SELECT id FROM public.locations WHERE store_id = '$STORE' AND code = 'main'")"
if [[ -z "$LOCATION" ]]; then
  echo "Main location fixture is missing"
  exit 1
fi

"${PSQL[@]}" >/dev/null <<SQL
INSERT INTO public.stock(product_id, location_id, quantity, reserved_quantity) VALUES
  ('$PRODUCT', '$LOCATION', 1, 0),
  ('$PRODUCT2', '$LOCATION', 5, 0);

INSERT INTO public.customers(id, store_id, code, name, current_debt, is_active)
VALUES ('$CUSTOMER', '$STORE', 'C3-CONC-C1', 'C3 Concurrency Customer', 100, TRUE);

INSERT INTO public.invoices(
  id, store_id, invoice_number, type, customer_id, invoice_date,
  subtotal, discount_total, tax_total, total_amount, paid_amount, remaining_amount,
  payment_method, status, created_by
) VALUES (
  '$INVOICE', '$STORE', 'C3-CONC-INV-1', 'SALE', '$CUSTOMER', NOW(),
  100, 0, 0, 100, 0, 100, 'CASH', 'OPEN', '$SELLER'
);
SQL

# Runs one session inside a transaction. Both sessions meet at a two-way
# advisory barrier before either calls the business RPC, so they contend for
# real.
#
# Each session holds its own session-level shared lock and waits for the peer
# key. Session-level locks are not released by COMMIT, so a peer that already
# finished its transaction is still visible to the other session. Counting
# holders of a single transaction-level lock was one-way: a session could pass,
# commit and release the lock before the other session polled, which left the
# slower session waiting without a peer.
run_session() {
  local output="$1" own_key="$2" peer_key="$3" device="$4" token="$5" function_name="$6" op="$7" payload="$8"
  "${PSQL[@]}" -X -qAt >"$output.out" 2>"$output.err" <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub', '$SELLER_AUTH', TRUE) \\g /dev/null
SELECT set_config('request.jwt.claim.role', 'authenticated', TRUE) \\g /dev/null
SET LOCAL ROLE authenticated;
SELECT pg_advisory_lock_shared($own_key::bigint) \\g /dev/null
DO \$barrier\$
DECLARE
  v_arrived integer;
  v_wait integer := 0;
  v_diag text;
BEGIN
  LOOP
    SELECT count(*) INTO v_arrived
      FROM pg_locks
     WHERE locktype = 'advisory'
       AND classid = 0
       AND objid = $peer_key
       AND objsubid = 1
       AND mode = 'ShareLock'
       AND granted;
    EXIT WHEN v_arrived >= 1;
    v_wait := v_wait + 1;
    IF v_wait >= 1500 THEN
      SELECT string_agg(format('pid=%s state=%s wait=%s/%s query=%s',
        pid, state, wait_event_type, wait_event, left(query, 100)), chr(10))
        INTO v_diag
        FROM pg_stat_activity
       WHERE datname = current_database() AND pid <> pg_backend_pid();
      RAISE EXCEPTION 'C3 concurrency barrier timeout (own key %, peer key %). Other sessions:%',
        $own_key, $peer_key, chr(10) || coalesce(v_diag, 'none');
    END IF;
    PERFORM pg_sleep(0.02);
  END LOOP;
  -- Hold our arrival marker for a moment after the peer confirmed it, so a
  -- fast business path cannot release the marker before the peer sees it.
  PERFORM pg_sleep(0.25);
END
\$barrier\$;
SELECT public.$function_name('$STORE', '$op', '$payload'::jsonb, '$device', '$token');
COMMIT;
SQL
}

latest_json() {
  grep -E '^\{.*\}$' "$1.out" | tail -n1 || true
}

fail_with_logs() {
  echo "$1"
  for prefix in "$2" "$3"; do
    echo "--- $prefix stdout ---"; sed -n 'l' "$prefix.out" 2>/dev/null || true
    echo "--- $prefix stderr ---"; cat "$prefix.err" 2>/dev/null || true
  done
  exit 1
}

###############################################################################
# Case 1: two devices sell the last unit offline.
###############################################################################
OP_A="$(uuid)"
OP_B="$(uuid)"
INV_A="$(uuid)"
INV_B="$(uuid)"
PAYLOAD_A="$(jq -nc --arg id "$INV_A" --arg product "$PRODUCT" \
  '{id:$id,invoice_number:"C3-CONC-SALE-A",paid_amount:100,payment_method:"CASH",
    items:[{product_id:$product,quantity:1,unit_id:"pcs",unit_price:100,expected_available_quantity:1}]}')"
PAYLOAD_B="$(jq -nc --arg id "$INV_B" --arg product "$PRODUCT" \
  '{id:$id,invoice_number:"C3-CONC-SALE-B",paid_amount:100,payment_method:"CASH",
    items:[{product_id:$product,quantity:1,unit_id:"pcs",unit_price:100,expected_available_quantity:1}]}')"

run_session "$tmpdir/sale-a" 917263451 917263461 "$DEV_A" "$TOKEN_A" process_sale_invoice "$OP_A" "$PAYLOAD_A" &
pid_a=$!
run_session "$tmpdir/sale-b" 917263461 917263451 "$DEV_B" "$TOKEN_B" process_sale_invoice "$OP_B" "$PAYLOAD_B" &
pid_b=$!
set +e
wait "$pid_a"; status_a=$?
wait "$pid_b"; status_b=$?
set -e
if [[ $status_a -ne 0 || $status_b -ne 0 ]]; then
  fail_with_logs "A sale session exited unexpectedly (A=$status_a B=$status_b)" "$tmpdir/sale-a" "$tmpdir/sale-b"
fi

SALE_JSON_A="$(latest_json "$tmpdir/sale-a")"
SALE_JSON_B="$(latest_json "$tmpdir/sale-b")"
if ! printf '%s\n%s\n' "$SALE_JSON_A" "$SALE_JSON_B" | jq -s -e '
  length == 2
  and ([.[] | select(.success == true)] | length) == 1
  and ([.[] | select(.success == false and .conflict == true and .conflict_type == "INVENTORY")] | length) == 1
' >/dev/null; then
  fail_with_logs "Expected one successful sale and one INVENTORY conflict" "$tmpdir/sale-a" "$tmpdir/sale-b"
fi

if jq -e '.conflict == true' <<<"$SALE_JSON_A" >/dev/null; then
  LOSER_DEVICE="$DEV_A"; LOSER_OP="$OP_A"; LOSER_INVOICE="$INV_A"
else
  LOSER_DEVICE="$DEV_B"; LOSER_OP="$OP_B"; LOSER_INVOICE="$INV_B"
fi

"${PSQL[@]}" >/dev/null <<SQL
DO \$sale_assert\$
DECLARE
  v_conflict_id UUID;
BEGIN
  IF (SELECT quantity FROM public.stock WHERE product_id = '$PRODUCT'::UUID) <> 0 THEN
    RAISE EXCEPTION 'C3 concurrent sale did not leave stock at zero';
  END IF;
  IF (SELECT count(*) FROM public.invoices
       WHERE id IN ('$INV_A'::UUID, '$INV_B'::UUID)) <> 1 THEN
    RAISE EXCEPTION 'C3 concurrent sale did not keep exactly one invoice';
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoices WHERE id = '$LOSER_INVOICE'::UUID) THEN
    RAISE EXCEPTION 'C3 applied the losing sale';
  END IF;
  SELECT sc.id INTO v_conflict_id
    FROM public.sync_conflicts sc
   WHERE sc.store_id = '$STORE'::UUID
     AND sc.operation_id = '$LOSER_OP'::UUID
     AND sc.conflict_type = 'INVENTORY';
  IF v_conflict_id IS NULL THEN
    RAISE EXCEPTION 'C3 did not record the losing INVENTORY conflict';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = v_conflict_id
       AND sc.device_id = '$LOSER_DEVICE'::UUID
       AND sc.resolution_status = 'PENDING'
  ) THEN
    RAISE EXCEPTION 'C3 INVENTORY conflict did not record the losing device';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = v_conflict_id
       AND e.event_type = 'CONFLICT_DETECTED'
       AND e.device_id = '$LOSER_DEVICE'::UUID
  ) THEN
    RAISE EXCEPTION 'C3 INVENTORY detection event did not record the losing device';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.audit_logs a
     WHERE a.store_id = '$STORE'::UUID
       AND a.action = 'CONFLICT_DETECTED'
       AND a.entity_id = v_conflict_id
       AND a.new_values_json->>'device_id' = '$LOSER_DEVICE'
  ) THEN
    RAISE EXCEPTION 'C3 INVENTORY audit row did not record the losing device';
  END IF;
  IF (SELECT count(*) FROM public.sync_conflicts
       WHERE store_id = '$STORE'::UUID) <> 1 THEN
    RAISE EXCEPTION 'C3 concurrent sale created an unexpected conflict count';
  END IF;
  RAISE NOTICE 'PASS: C3 two-session sale serialization (one sale, one INVENTORY conflict, device recorded)';
END
\$sale_assert\$;
SQL

###############################################################################
# Case 2: two devices send a customer payment above the remaining balance.
###############################################################################
OP_C="$(uuid)"
OP_D="$(uuid)"
PAY_C="$(uuid)"
PAY_D="$(uuid)"
PAYLOAD_C="$(jq -nc --arg id "$PAY_C" --arg customer "$CUSTOMER" \
  '{id:$id,customer_id:$customer,amount:60,payment_method:"CASH",expected_customer_debt:100}')"
PAYLOAD_D="$(jq -nc --arg id "$PAY_D" --arg customer "$CUSTOMER" \
  '{id:$id,customer_id:$customer,amount:60,payment_method:"CASH",expected_customer_debt:100}')"

run_session "$tmpdir/pay-a" 917263452 917263462 "$DEV_A" "$TOKEN_A" process_customer_payment "$OP_C" "$PAYLOAD_C" &
pid_c=$!
run_session "$tmpdir/pay-b" 917263462 917263452 "$DEV_B" "$TOKEN_B" process_customer_payment "$OP_D" "$PAYLOAD_D" &
pid_d=$!
set +e
wait "$pid_c"; status_c=$?
wait "$pid_d"; status_d=$?
set -e
if [[ $status_c -ne 0 || $status_d -ne 0 ]]; then
  fail_with_logs "A payment session exited unexpectedly (C=$status_c D=$status_d)" "$tmpdir/pay-a" "$tmpdir/pay-b"
fi

PAY_JSON_C="$(latest_json "$tmpdir/pay-a")"
PAY_JSON_D="$(latest_json "$tmpdir/pay-b")"
if ! printf '%s\n%s\n' "$PAY_JSON_C" "$PAY_JSON_D" | jq -s -e '
  length == 2
  and ([.[] | select(.success == true)] | length) == 1
  and ([.[] | select(.success == false and .conflict == true and .conflict_type == "CUSTOMER_DEBT")] | length) == 1
' >/dev/null; then
  fail_with_logs "Expected one successful payment and one CUSTOMER_DEBT conflict" "$tmpdir/pay-a" "$tmpdir/pay-b"
fi

if jq -e '.conflict == true' <<<"$PAY_JSON_C" >/dev/null; then
  PAY_LOSER_DEVICE="$DEV_A"; PAY_LOSER_OP="$OP_C"; PAY_LOSER_ID="$PAY_C"
else
  PAY_LOSER_DEVICE="$DEV_B"; PAY_LOSER_OP="$OP_D"; PAY_LOSER_ID="$PAY_D"
fi

"${PSQL[@]}" >/dev/null <<SQL
DO \$payment_assert\$
DECLARE
  v_conflict_id UUID;
BEGIN
  IF (SELECT current_debt FROM public.customers WHERE id = '$CUSTOMER'::UUID) IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'C3 concurrent payment left the wrong customer debt';
  END IF;
  IF (SELECT count(*) FROM public.customer_payments
       WHERE id IN ('$PAY_C'::UUID, '$PAY_D'::UUID)) <> 1 THEN
    RAISE EXCEPTION 'C3 concurrent payment did not keep exactly one payment';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_payments WHERE id = '$PAY_LOSER_ID'::UUID) THEN
    RAISE EXCEPTION 'C3 applied the losing payment';
  END IF;
  IF (SELECT remaining_amount FROM public.invoices WHERE id = '$INVOICE'::UUID) IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'C3 concurrent payment did not auto-allocate the winning payment once';
  END IF;
  SELECT sc.id INTO v_conflict_id
    FROM public.sync_conflicts sc
   WHERE sc.store_id = '$STORE'::UUID
     AND sc.operation_id = '$PAY_LOSER_OP'::UUID
     AND sc.conflict_type = 'CUSTOMER_DEBT'
     AND sc.table_name = 'customers';
  IF v_conflict_id IS NULL THEN
    RAISE EXCEPTION 'C3 did not record the losing CUSTOMER_DEBT conflict';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts sc
     WHERE sc.id = v_conflict_id
       AND sc.device_id = '$PAY_LOSER_DEVICE'::UUID
       AND sc.detected_by_user_id = '$SELLER'::UUID
  ) THEN
    RAISE EXCEPTION 'C3 CUSTOMER_DEBT conflict did not record the losing device';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflict_events e
     WHERE e.conflict_id = v_conflict_id
       AND e.event_type = 'CONFLICT_DETECTED'
       AND e.device_id = '$PAY_LOSER_DEVICE'::UUID
  ) THEN
    RAISE EXCEPTION 'C3 CUSTOMER_DEBT detection event did not record the losing device';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE store_id = '$STORE'::UUID AND conflict_type = 'INVOICE'
  ) THEN
    RAISE EXCEPTION 'C3 concurrent payment created an INVOICE conflict without a voided or amended invoice';
  END IF;
  RAISE NOTICE 'PASS: C3 two-session payment serialization (one payment, one CUSTOMER_DEBT conflict, device recorded)';
END
\$payment_assert\$;
SQL
