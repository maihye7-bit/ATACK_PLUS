#!/usr/bin/env bash
# Phase A / C4.2 Phase 1 multi-session concurrency regression.
#
# Two real PostgreSQL sessions prove:
#   A. two concurrent amendments on one invoice apply once; the loser records
#      an INVOICE conflict that commits with no business effect;
#   B. an amendment and a stale return serialise; the return records INVOICE;
#   C. two concurrent settlement reversals of one allocation apply once; the
#      loser records INVOICE;
#   D. two concurrent stock-movement reversals cannot exceed the original
#      quantity (the trigger locks the original movement);
#   E. two concurrent returns of the last unit cannot return it twice.
#
# Requirements: PostgreSQL 16, the full migration chain, psql, jq.
# Environment: PGHOST, PGPORT, PGUSER, PGPASSWORD, PGDATABASE.
set -euo pipefail

: "${PGPASSWORD:?PGPASSWORD is required}"
PGHOST="${PGHOST:-localhost}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGDATABASE="${PGDATABASE:-atack_plus_test}"
PSQL=(psql -X -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" -v ON_ERROR_STOP=1)
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

q() { "${PSQL[@]}" -X -qAt "$@"; }

json_out() { grep -E '^\{.*\}$' "$1" | tail -n1 || true; }

check_eq() {
  local label="$1" got="$2" want="$3"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $label (got='$got' want='$want')"
    exit 1
  fi
  echo "PASS: $label = $got"
}

wait_for_output() {
  local log="$1" pattern="$2" i
  for i in $(seq 1 240); do
    if grep -q "$pattern" "$log" 2>/dev/null; then return 0; fi
    sleep 0.05
  done
  return 1
}

wait_for_lock() {
  local marker="$1" i n
  for i in $(seq 1 240); do
    n="$(q -c "SELECT count(*) FROM pg_stat_activity
                WHERE datname = current_database()
                  AND pid <> pg_backend_pid()
                  AND wait_event_type = 'Lock'
                  AND query LIKE '%${marker}%'")"
    if [[ "$n" != "0" ]]; then echo "LOCK_WAIT marker=${marker}"; return 0; fi
    sleep 0.05
  done
  return 1
}

RUN="$(q -c "SELECT substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)")"
STORE="$RUN-0000-4000-8000-000000000001"
OWNER="$RUN-1000-4000-8000-000000000001"
AUTH="$RUN-2000-4000-8000-000000000001"
PRODUCT="$RUN-3000-4000-8000-000000000001"
CUSTOMER="$RUN-4000-4000-8000-000000000001"
echo "C4.2 concurrency run prefix: ${RUN}"

"${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.stores(id,name) VALUES ('$STORE','C4.2 Concurrency Store');
INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
VALUES ('$OWNER','$AUTH','$STORE','c42_conc_${RUN}','Owner',TRUE);
INSERT INTO public.user_roles(user_id,role_id) VALUES ('$OWNER','owner');
INSERT INTO public.products(id,store_id,name,primary_unit_id,cost_price,default_sale_price,is_active)
VALUES ('$PRODUCT','$STORE','Concurrency Product','pcs',5,10,TRUE);
INSERT INTO public.stock(product_id,location_id,quantity,reserved_quantity)
SELECT '$PRODUCT', l.id, 500, 0 FROM public.locations l
 WHERE l.store_id='$STORE' AND l.code='main';
INSERT INTO public.customers(id,store_id,code,name,current_debt,credit_balance,is_active)
VALUES ('$CUSTOMER','$STORE','CONC-C1','Concurrency Customer',0,0,TRUE);
SQL

"${PSQL[@]}" -qAt >"$TMP/device.json" 2>"$TMP/device.err" <<SQL
BEGIN;
SET LOCAL request.jwt.claim.sub = '$AUTH';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT public.register_sync_device('$OWNER','C4.2 Concurrency Device','DESKTOP')::text;
COMMIT;
SQL
DEVICE_JSON="$(json_out "$TMP/device.json")"
if [[ -z "$DEVICE_JSON" ]]; then cat "$TMP/device.json" "$TMP/device.err"; exit 1; fi
DEVICE="$(jq -r '.device_id' <<<"$DEVICE_JSON")"
TOKEN="$(jq -r '.device_token' <<<"$DEVICE_JSON")"
if [[ -z "$DEVICE" || -z "$TOKEN" || "$DEVICE" == "null" ]]; then echo "FAIL: device registration"; exit 1; fi

new_sale() { # invoice item qty invoice_no
  "${PSQL[@]}" -qAt >/dev/null <<SQL
BEGIN;
SET LOCAL request.jwt.claim.sub = '$AUTH';
SET LOCAL request.jwt.claim.role = 'authenticated';
SELECT public.process_sale_invoice('$STORE',gen_random_uuid(),
  jsonb_build_object('id','$1','invoice_number','$4','customer_id','$CUSTOMER','payment_method','CASH',
    'items',jsonb_build_array(jsonb_build_object('id','$2','product_id','$PRODUCT',
      'quantity',$3,'unit_id','pcs','unit_price',10))))::text;
COMMIT;
SQL
}

run_amendment() { # log marker op corr invoice expected qty sleep
  local log="$1" marker="$2" op="$3" corr="$4" inv="$5" expected="$6" qty="$7" sleep_s="$8"
  "${PSQL[@]}" -qAt >"$log" 2>"$log.err" <<SQL
\set VERBOSITY verbose
BEGIN;
SET LOCAL request.jwt.claim.sub = '$AUTH';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT /* $marker */ public.process_invoice_amendment('$STORE','$op',
  jsonb_build_object('id','$corr','invoice_id','$inv',
    'expected_billing_version',$expected,'expected_settlement_version',$expected,
    'reason','C4.2 concurrency amendment',
    'lines',jsonb_build_array(jsonb_build_object('action','CHANGE_QTY',
      'invoice_item_id','$ITEM','quantity',$qty))),'$DEVICE','$TOKEN')::text;
SELECT pg_sleep($sleep_s);
COMMIT;
SQL
}

run_return() { # log marker op return invoice expected qty sleep
  local log="$1" marker="$2" op="$3" ret="$4" inv="$5" expected="$6" qty="$7" sleep_s="$8"
  "${PSQL[@]}" -qAt >"$log" 2>"$log.err" <<SQL
\set VERBOSITY verbose
BEGIN;
SET LOCAL request.jwt.claim.sub = '$AUTH';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT /* $marker */ public.process_sale_return('$STORE','$op',
  jsonb_build_object('id','$ret','invoice_id','$inv','return_number','CONC-'||right('$op',8),
    'refund_method','CREDIT','expected_billing_version',$expected,
    'expected_settlement_version',$expected,
    'items',jsonb_build_array(jsonb_build_object('invoice_item_id','$ITEM',
      'product_id','$PRODUCT','quantity',$qty,'unit_id','pcs'))),'$DEVICE','$TOKEN')::text;
SELECT pg_sleep($sleep_s);
COMMIT;
SQL
}

run_reversal() { # log marker op corr invoice allocation sleep
  local log="$1" marker="$2" op="$3" corr="$4" inv="$5" alloc="$6" sleep_s="$7"
  "${PSQL[@]}" -qAt >"$log" 2>"$log.err" <<SQL
\set VERBOSITY verbose
BEGIN;
SET LOCAL request.jwt.claim.sub = '$AUTH';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT /* $marker */ public.process_invoice_settlement_reversal('$STORE','$op',
  jsonb_build_object('id','$corr','invoice_id','$inv',
    'expected_billing_version',1,'expected_settlement_version',2,
    'reason','C4.2 concurrency reversal','settlement_target','CREDIT',
    'allocation_ids',jsonb_build_array('$alloc')),'$DEVICE','$TOKEN')::text;
SELECT pg_sleep($sleep_s);
COMMIT;
SQL
}

# ===========================================================================
# A. Two concurrent amendments with the same expected version.
# ===========================================================================
INV_A="$RUN-a000-4000-8000-000000000001"
ITEM="$RUN-a100-4000-8000-000000000001"
new_sale "$INV_A" "$ITEM" 4 "CONC-A"
echo "--- Scenario A: concurrent amendments ---"
run_amendment "$TMP/a1.log" "C42C_A1" "$RUN-a200-4000-8000-000000000001" \
  "$RUN-a300-4000-8000-000000000001" "$INV_A" 1 3 2 &
PID_A1=$!
wait_for_output "$TMP/a1.log" '"success": true' || { cat "$TMP/a1.log" "$TMP/a1.log.err"; exit 1; }
run_amendment "$TMP/a2.log" "C42C_A2" "$RUN-a200-4000-8000-000000000002" \
  "$RUN-a300-4000-8000-000000000002" "$INV_A" 1 2 0 &
PID_A2=$!
wait_for_lock "C42C_A2" || { echo "FAIL: A2 did not wait"; exit 1; }
wait "$PID_A1"; wait "$PID_A2"
A1="$(json_out "$TMP/a1.log")"; A2="$(json_out "$TMP/a2.log")"
jq -e '.success == true and .billing_version == 2' <<<"$A1" >/dev/null \
  || { echo "FAIL: A1 result $A1"; exit 1; }
jq -e '.conflict == true and .conflict_type == "INVOICE"' <<<"$A2" >/dev/null \
  || { echo "FAIL: A2 result $A2"; exit 1; }
check_eq "A correction count" "$(q -c "SELECT count(*) FROM public.invoice_correction_documents WHERE invoice_id='$INV_A'")" "1"
check_eq "A conflict count" "$(q -c "SELECT count(*) FROM public.sync_conflicts WHERE operation_id='$RUN-a200-4000-8000-000000000002'")" "1"
check_eq "A invoice versions" "$(q -c "SELECT billing_version::text||','||settlement_version FROM public.invoices WHERE id='$INV_A'")" "2,2"
check_eq "A effective quantity" "$(q -c "SELECT quantity FROM public.v_invoice_effective_lines WHERE invoice_item_id='$ITEM'")" "3.0000"
check_eq "A stock" "$(q -c "SELECT quantity FROM public.stock WHERE product_id='$PRODUCT' AND location_id=(SELECT id FROM public.locations WHERE store_id='$STORE' AND code='main')")" "497.0000"
echo "PASS: Scenario A"

# ===========================================================================
# B. Amendment concurrent with a return that read billing_version 1.
# ===========================================================================
INV_B="$RUN-b000-4000-8000-000000000001"
ITEM="$RUN-b100-4000-8000-000000000001"
new_sale "$INV_B" "$ITEM" 3 "CONC-B"
echo "--- Scenario B: amendment vs stale return ---"
run_amendment "$TMP/b1.log" "C42C_B1" "$RUN-b200-4000-8000-000000000001" \
  "$RUN-b300-4000-8000-000000000001" "$INV_B" 1 2 2 &
PID_B1=$!
wait_for_output "$TMP/b1.log" '"success": true' || { cat "$TMP/b1.log" "$TMP/b1.log.err"; exit 1; }
run_return "$TMP/b2.log" "C42C_B2" "$RUN-b200-4000-8000-000000000002" \
  "$RUN-b300-4000-8000-000000000002" "$INV_B" 1 1 0 &
PID_B2=$!
wait_for_lock "C42C_B2" || { echo "FAIL: B2 did not wait"; exit 1; }
wait "$PID_B1"; wait "$PID_B2"
B2="$(json_out "$TMP/b2.log")"
jq -e '.conflict == true and .conflict_type == "INVOICE"' <<<"$B2" >/dev/null \
  || { echo "FAIL: B2 result $B2"; exit 1; }
check_eq "B return rows" "$(q -c "SELECT count(*) FROM public.sales_returns WHERE original_invoice_id='$INV_B'")" "0"
check_eq "B conflict rows" "$(q -c "SELECT count(*) FROM public.sync_conflicts WHERE operation_id='$RUN-b200-4000-8000-000000000002'")" "1"
check_eq "B invoice versions" "$(q -c "SELECT billing_version::text||','||settlement_version FROM public.invoices WHERE id='$INV_B'")" "2,2"
check_eq "B stock" "$(q -c "SELECT quantity FROM public.stock WHERE product_id='$PRODUCT' AND location_id=(SELECT id FROM public.locations WHERE store_id='$STORE' AND code='main')")" "495.0000"
echo "PASS: Scenario B"

# ===========================================================================
# C. Two concurrent settlement reversals of the same allocation.
# ===========================================================================
INV_C="$RUN-c000-4000-8000-000000000001"
ITEM="$RUN-c100-4000-8000-000000000001"
new_sale "$INV_C" "$ITEM" 2 "CONC-C"
"${PSQL[@]}" -qAt >/dev/null <<SQL
BEGIN;
SET LOCAL request.jwt.claim.sub = '$AUTH';
SET LOCAL request.jwt.claim.role = 'authenticated';
SELECT public.process_customer_payment('$STORE','$RUN-c200-4000-8000-000000000009',
  jsonb_build_object('id','$RUN-c300-4000-8000-000000000009','customer_id','$CUSTOMER',
    'amount',20,'payment_method','CASH',
    'allocations',jsonb_build_array(jsonb_build_object('invoice_id','$INV_C','amount',20))))::text;
COMMIT;
SQL
ALLOC="$(q -c "SELECT id FROM public.payment_allocations WHERE invoice_id='$INV_C' AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl WHERE rl.allocation_id=public.payment_allocations.id) LIMIT 1")"
if [[ -z "$ALLOC" ]]; then echo "FAIL: C allocation missing"; exit 1; fi
echo "--- Scenario C: concurrent settlement reversals ---"
run_reversal "$TMP/c1.log" "C42C_C1" "$RUN-c200-4000-8000-000000000001" \
  "$RUN-c300-4000-8000-000000000001" "$INV_C" "$ALLOC" 2 &
PID_C1=$!
wait_for_output "$TMP/c1.log" '"success": true' || { cat "$TMP/c1.log" "$TMP/c1.log.err"; exit 1; }
run_reversal "$TMP/c2.log" "C42C_C2" "$RUN-c200-4000-8000-000000000002" \
  "$RUN-c300-4000-8000-000000000002" "$INV_C" "$ALLOC" 0 &
PID_C2=$!
wait_for_lock "C42C_C2" || { echo "FAIL: C2 did not wait"; exit 1; }
wait "$PID_C1"; wait "$PID_C2"
C2="$(json_out "$TMP/c2.log")"
jq -e '.conflict == true and .conflict_type == "INVOICE"' <<<"$C2" >/dev/null \
  || { echo "FAIL: C2 result $C2"; exit 1; }
check_eq "C reversal lines" "$(q -c "SELECT count(*) FROM public.invoice_settlement_reversal_lines WHERE allocation_id='$ALLOC'")" "1"
check_eq "C conflict rows" "$(q -c "SELECT count(*) FROM public.sync_conflicts WHERE operation_id='$RUN-c200-4000-8000-000000000002'")" "1"
check_eq "C invoice paid/settlement" "$(q -c "SELECT paid_amount::text||','||settlement_version FROM public.invoices WHERE id='$INV_C'")" "0.0000,3"
echo "PASS: Scenario C"

# ===========================================================================
# D. Two concurrent reversals of one stock movement cannot over-reverse it.
# ===========================================================================
INV_D="$RUN-d000-4000-8000-000000000001"
ITEM="$RUN-d100-4000-8000-000000000001"
new_sale "$INV_D" "$ITEM" 1 "CONC-D"
ORIG="$(q -c "SELECT id FROM public.stock_movements WHERE invoice_item_id='$ITEM' AND correction_id IS NULL AND reversal_of_movement_id IS NULL AND type='OUT' LIMIT 1")"
LOC="$(q -c "SELECT location_id FROM public.stock_movements WHERE id='$ORIG'")"
if [[ -z "$ORIG" || -z "$LOC" ]]; then echo "FAIL: D original movement missing"; exit 1; fi
"${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.invoice_correction_documents(
  id,store_id,invoice_id,correction_type,operation_id,request_hash,
  expected_billing_version,expected_settlement_version,
  billing_version_before,billing_version_after,settlement_version_before,settlement_version_after,
  total_before,total_after,paid_before,paid_after,remaining_before,remaining_after,
  reason,before_json,after_json,created_by)
VALUES
 ('$RUN-d300-4000-8000-000000000001','$STORE','$INV_D','AMENDMENT','$RUN-d200-4000-8000-000000000001',repeat('a',64),
  1,1,1,2,1,2,10,10,0,0,10,10,'D concurrency one','{}','{}','$OWNER'),
 ('$RUN-d300-4000-8000-000000000002','$STORE','$INV_D','AMENDMENT','$RUN-d200-4000-8000-000000000002',repeat('b',64),
  1,1,1,2,1,2,10,10,0,0,10,10,'D concurrency two','{}','{}','$OWNER');
SQL

run_d_insert() { # log marker correction
  local log="$1" marker="$2" corr="$3"
  "${PSQL[@]}" -qAt >"$log" 2>"$log.err" <<SQL
\set VERBOSITY verbose
BEGIN;
INSERT /* $marker */ INTO public.stock_movements(
  store_id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
  reference_id,reference_type,reason,user_id,invoice_item_id,correction_id,reversal_of_movement_id)
VALUES ('$STORE','$PRODUCT','$LOC','RETURN_IN',1,'pcs',5,5,
  '$INV_D','invoice','D concurrent reversal','$OWNER','$ITEM','$corr','$ORIG');
SELECT /* $marker */ 'D_INSERTED';
SELECT pg_sleep(2);
COMMIT;
SQL
}

echo "--- Scenario D: concurrent stock reversal ---"
run_d_insert "$TMP/d1.log" "C42C_D1" "$RUN-d300-4000-8000-000000000001" &
PID_D1=$!
wait_for_output "$TMP/d1.log" 'D_INSERTED' || { cat "$TMP/d1.log" "$TMP/d1.log.err"; exit 1; }
run_d_insert "$TMP/d2.log" "C42C_D2" "$RUN-d300-4000-8000-000000000002" &
PID_D2=$!
wait_for_lock "C42C_D2" || { echo "FAIL: D2 did not wait"; exit 1; }
wait "$PID_D1"
if wait "$PID_D2"; then echo "FAIL: D2 over-reversal was accepted"; cat "$TMP/d2.log"; exit 1; fi
if ! grep -q 'STOCK_MOVEMENT_ALREADY_REVERSED' "$TMP/d2.log" "$TMP/d2.log.err"; then
  echo "FAIL: D2 failed with an unexpected error"; cat "$TMP/d2.log" "$TMP/d2.log.err"; exit 1
fi
check_eq "D reversal rows" "$(q -c "SELECT count(*) FROM public.stock_movements WHERE reversal_of_movement_id='$ORIG'")" "1"
check_eq "D reversed quantity" "$(q -c "SELECT COALESCE(SUM(quantity),0) FROM public.stock_movements WHERE reversal_of_movement_id='$ORIG'")" "1.0000"
echo "PASS: Scenario D"

# ===========================================================================
# E. Two concurrent returns of the last unit cannot return it twice.
# ===========================================================================
INV_E="$RUN-e000-4000-8000-000000000001"
ITEM="$RUN-e100-4000-8000-000000000001"
new_sale "$INV_E" "$ITEM" 1 "CONC-E"
echo "--- Scenario E: concurrent returns ---"
run_return "$TMP/e1.log" "C42C_E1" "$RUN-e200-4000-8000-000000000001" \
  "$RUN-e300-4000-8000-000000000001" "$INV_E" 1 1 2 &
PID_E1=$!
wait_for_output "$TMP/e1.log" '"success": true' || { cat "$TMP/e1.log" "$TMP/e1.log.err"; exit 1; }
run_return "$TMP/e2.log" "C42C_E2" "$RUN-e200-4000-8000-000000000002" \
  "$RUN-e300-4000-8000-000000000002" "$INV_E" 1 1 0 &
PID_E2=$!
wait_for_lock "C42C_E2" || { echo "FAIL: E2 did not wait"; exit 1; }
wait "$PID_E1"
if wait "$PID_E2"; then echo "FAIL: E2 over-return was accepted"; cat "$TMP/e2.log"; exit 1; fi
if ! grep -q 'Return quantity exceeds' "$TMP/e2.log" "$TMP/e2.log.err"; then
  echo "FAIL: E2 failed with an unexpected error"; cat "$TMP/e2.log" "$TMP/e2.log.err"; exit 1
fi
check_eq "E return rows" "$(q -c "SELECT count(*) FROM public.sales_returns WHERE original_invoice_id='$INV_E'")" "1"
check_eq "E returned quantity" "$(q -c "SELECT COALESCE(SUM(quantity),0) FROM public.return_items WHERE invoice_item_id='$ITEM'")" "1.0000"
check_eq "E stock" "$(q -c "SELECT quantity FROM public.stock WHERE product_id='$PRODUCT' AND location_id=(SELECT id FROM public.locations WHERE store_id='$STORE' AND code='main')")" "492.0000"
echo "PASS: Scenario E"

echo "C4.2 Phase 1 two-session concurrency regression passed"
