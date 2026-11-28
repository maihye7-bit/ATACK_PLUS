#!/usr/bin/env bash
set -euo pipefail

: "${PGPASSWORD:?PGPASSWORD must be set by the CI job}"
PSQL=(psql -h localhost -U postgres -d atack_plus_test -v ON_ERROR_STOP=1 -qAt)
STORE="a3000000-0000-4000-8000-000000000001"
OWNER_AUTH="a3000000-0000-4000-8000-000000000101"
OWNER="a3000000-0000-4000-8000-000000000011"
PRODUCT="a3000000-0000-4000-8000-000000000021"
DEVICE="a3000000-0000-4000-8000-000000000201"
TOKEN="$(printf 'c%.0s' {1..64})"
TRANSFER_A="a3000000-0000-4000-8000-000000000202"
TRANSFER_B="a3000000-0000-4000-8000-000000000203"
OP_CREATE_A="a3000000-0000-4000-8000-000000000204"
OP_CREATE_B="a3000000-0000-4000-8000-000000000205"
OP_SEND_A="a3000000-0000-4000-8000-000000000206"
OP_SEND_B="a3000000-0000-4000-8000-000000000207"

MAIN="$("${PSQL[@]}" -c "SELECT id FROM public.locations WHERE store_id='$STORE' AND code='main' AND is_active")"
WAREHOUSE="$("${PSQL[@]}" -c "SELECT id FROM public.locations WHERE store_id='$STORE' AND code='warehouse' AND is_active")"
if [[ -z "$MAIN" || -z "$WAREHOUSE" ]]; then
  echo "Transfer concurrency fixture warehouses are missing" >&2
  exit 1
fi

"${PSQL[@]}" <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub','$OWNER_AUTH',TRUE);
INSERT INTO public.devices(id,store_id,device_name,device_type,is_online)
VALUES('$DEVICE','$STORE','Transfer concurrency device','DESKTOP',TRUE);
INSERT INTO public.device_credentials(device_id,store_id,user_id,registered_by,token_hash,credential_version,issued_at)
VALUES('$DEVICE','$STORE','$OWNER','$OWNER',
 encode(public.atack_digest(convert_to('$TOKEN','UTF8'),'sha256'),'hex'),1,NOW());
SELECT public.create_stock_transfer('$STORE','$OP_CREATE_A',
 jsonb_build_object('id','$TRANSFER_A','source_location_id','$MAIN','destination_location_id','$WAREHOUSE',
 'reason','concurrent send A','device_id','$DEVICE','device_token','$TOKEN',
 'items',jsonb_build_array(jsonb_build_object('product_id','$PRODUCT','quantity',6,'unit_id','pcs'))));
SELECT public.create_stock_transfer('$STORE','$OP_CREATE_B',
 jsonb_build_object('id','$TRANSFER_B','source_location_id','$MAIN','destination_location_id','$WAREHOUSE',
 'reason','concurrent send B','device_id','$DEVICE','device_token','$TOKEN',
 'items',jsonb_build_array(jsonb_build_object('product_id','$PRODUCT','quantity',6,'unit_id','pcs'))));
COMMIT;
SQL

CMD_A="BEGIN; SELECT set_config('request.jwt.claim.sub','$OWNER_AUTH',TRUE); SELECT public.send_stock_transfer('$STORE','$OP_SEND_A',jsonb_build_object('transfer_id','$TRANSFER_A','device_id','$DEVICE','device_token','$TOKEN')); COMMIT;"
CMD_B="BEGIN; SELECT set_config('request.jwt.claim.sub','$OWNER_AUTH',TRUE); SELECT public.send_stock_transfer('$STORE','$OP_SEND_B',jsonb_build_object('transfer_id','$TRANSFER_B','device_id','$DEVICE','device_token','$TOKEN')); COMMIT;"
OUT_A="$(mktemp)"
OUT_B="$(mktemp)"
set +e
"${PSQL[@]}" -c "$CMD_A" >"$OUT_A" 2>&1 &
PID_A=$!
"${PSQL[@]}" -c "$CMD_B" >"$OUT_B" 2>&1 &
PID_B=$!
wait "$PID_A"; STATUS_A=$?
wait "$PID_B"; STATUS_B=$?
set -e

if [[ "$STATUS_A" -eq 0 && "$STATUS_B" -eq 0 ]] || [[ "$STATUS_A" -ne 0 && "$STATUS_B" -ne 0 ]]; then
  cat "$OUT_A" "$OUT_B" >&2
  rm -f "$OUT_A" "$OUT_B"
  echo "Expected exactly one concurrent transfer send to succeed" >&2
  exit 1
fi
rm -f "$OUT_A" "$OUT_B"

"${PSQL[@]}" <<SQL
DO \$verify\$
DECLARE v_sent INTEGER; v_draft INTEGER; v_qty NUMERIC; v_moves INTEGER;
BEGIN
 SELECT COUNT(*) FILTER(WHERE status='IN_TRANSIT'),
        COUNT(*) FILTER(WHERE status='DRAFT')
   INTO v_sent,v_draft FROM public.stock_transfers
  WHERE id IN ('$TRANSFER_A','$TRANSFER_B');
 SELECT quantity INTO v_qty FROM public.stock
  WHERE store_id='$STORE' AND product_id='$PRODUCT' AND location_id='$MAIN';
 SELECT COUNT(*) INTO v_moves FROM public.stock_movements
  WHERE store_id='$STORE' AND reference_type='transfer'
    AND reference_id IN ('$TRANSFER_A','$TRANSFER_B') AND type='TRANSFER_OUT';
 IF v_sent<>1 OR v_draft<>1 OR v_qty<>6 OR v_moves<>1 THEN
   RAISE EXCEPTION 'Concurrent send invariant failed: sent %, draft %, source %, movements %',
     v_sent,v_draft,v_qty,v_moves;
 END IF;
END
\$verify\$;
SQL
# Close both fixtures and restore the source balance so later CI suites start clean.
"${PSQL[@]}" <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub','$OWNER_AUTH',TRUE);
SELECT public.cancel_stock_transfer('$STORE','a3000000-0000-4000-8000-000000000208',
 jsonb_build_object('transfer_id','$TRANSFER_A','device_id','$DEVICE','device_token','$TOKEN'));
SELECT public.cancel_stock_transfer('$STORE','a3000000-0000-4000-8000-000000000209',
 jsonb_build_object('transfer_id','$TRANSFER_B','device_id','$DEVICE','device_token','$TOKEN'));
COMMIT;
SQL

echo "PASS: concurrent transfer sends serialize; only one consumes the available stock"
