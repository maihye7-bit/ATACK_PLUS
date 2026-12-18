#!/usr/bin/env bash
# Phase A / C4.1 final two-session concurrency regression.
#
# Every scenario uses two real PostgreSQL sessions. The script records the
# lock-wait evidence from pg_stat_activity, session outputs, SQLSTATE/messages
# and final database state. It uses its own disposable fixtures.
#
# Requirements:
#   - PostgreSQL 16 with pgcrypto and the application auth schema/roles.
#   - An isolated test database with the full migration chain applied.
#   - bash, psql and jq.
#   - Environment: PGHOST (default localhost), PGPORT (5432),
#     PGUSER (postgres), PGDATABASE (atack_plus_test), PGPASSWORD (required).
#
# Run:
#   PGHOST=localhost PGPORT=5432 PGUSER=postgres \
#     PGDATABASE=atack_plus_test PGPASSWORD=<password> \
#     bash tests/phase-a-c4-1-final-concurrency.sh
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
  for i in $(seq 1 200); do
    if grep -q "$pattern" "$log" 2>/dev/null; then return 0; fi
    sleep 0.05
  done
  return 1
}

wait_for_lock() {
  local marker="$1" i row
  for i in $(seq 1 200); do
    row="$(q -c "SELECT COALESCE(json_agg(json_build_object(
      'pid', pid, 'state', state, 'wait_event_type', wait_event_type,
      'wait_event', wait_event, 'blocking_pids', pg_blocking_pids(pid),
      'query', left(query, 140))), '[]'::json)
      FROM pg_stat_activity
      WHERE datname = current_database()
        AND pid <> pg_backend_pid()
        AND wait_event_type = 'Lock'
        AND query LIKE '%${marker}%'" 2>/dev/null || true)"
    if [[ -n "$row" && "$row" != "[]" ]]; then
      echo "LOCK_WAIT marker=${marker} evidence=${row}"
      return 0
    fi
    sleep 0.05
  done
  return 1
}

seed_store_user() { # store owner auth label username
  "${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.stores(id, name) VALUES ('$1', '$4');
INSERT INTO public.users(id, auth_user_id, store_id, username, full_name, is_active)
VALUES ('$2', '$3', '$1', '$5', '$4 Owner', TRUE);
INSERT INTO public.user_roles(user_id, role_id) VALUES ('$2', 'owner');
SQL
}

register_device() { # auth owner label
  "${PSQL[@]}" -X -qAt >"$TMP/device.json" 2>"$TMP/device.err" <<SQL
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$1';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT public.register_sync_device('$2', '$3', 'DESKTOP')::text;
COMMIT;
SQL
  json_out "$TMP/device.json"
}

create_outbox() { # auth store device token record key payload
  "${PSQL[@]}" -X -qAt >"$TMP/outbox.json" 2>"$TMP/outbox.err" <<SQL
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$1';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT public.create_outbox_entry(
  '$2', '$3', 'categories', 'INSERT', '$5', '$6', $7::jsonb, '$4'
)::text;
COMMIT;
SQL
  grep -E '^[0-9a-f-]{36}$' "$TMP/outbox.json" | tail -n1
}

run_apply_session() { # log marker auth outbox device token sleep_s
  local log="$1" marker="$2" auth="$3" outbox="$4" device="$5" token="$6" sleep_s="$7"
  "${PSQL[@]}" -X -qAt >"$log" 2>"$log.err" <<SQL
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$auth';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT /* $marker */ public.apply_outbox_operation('$outbox', '$device', '$token')::text;
SELECT pg_sleep($sleep_s);
COMMIT;
SQL
}

run_resolve_session() { # log marker auth conflict resolution actor reason sleep_s
  local log="$1" marker="$2" auth="$3" conflict="$4" resolution="$5" actor="$6" reason="$7" sleep_s="$8"
  "${PSQL[@]}" -X -qAt >"$log" 2>"$log.err" <<SQL
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$auth';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT /* $marker */ public.resolve_sync_conflict(
  '$conflict', '$resolution', '$actor', '$reason', NULL
)::text;
SELECT pg_sleep($sleep_s);
COMMIT;
SQL
}

RUN="$(q -c "SELECT substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)")"
echo "C4.1f concurrency run prefix: ${RUN}"

# ===========================================================================
# Scenario A: concurrent identical resolution of one conflict.
# ===========================================================================
STORE_A="$RUN-0000-4000-8000-000000000001"
OWNER_A="$RUN-1000-4000-8000-000000000001"
AUTH_A="$RUN-2000-4000-8000-000000000001"
CAT_A="$RUN-3000-4000-8000-000000000001"
CONF_A="$RUN-4000-4000-8000-000000000001"

seed_store_user "$STORE_A" "$OWNER_A" "$AUTH_A" "C4.1f conc A" "c41f_${RUN}_a"
"${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.categories(id, store_id, name, is_active)
VALUES ('$CAT_A', '$STORE_A', 'C4.1f concurrent before', TRUE);
INSERT INTO public.sync_conflicts(
  id, store_id, table_name, record_uuid, conflict_type,
  local_record_json, remote_record_json, resolution_status
) VALUES (
  '$CONF_A', '$STORE_A', 'categories', '$CAT_A', 'DUPLICATE',
  jsonb_build_object('id', '$CAT_A', 'store_id', '$STORE_A', 'name', 'C4.1f concurrent local'),
  jsonb_build_object('id', '$CAT_A', 'store_id', '$STORE_A', 'name', 'C4.1f concurrent remote'),
  'PENDING'
);
SQL

echo "--- Scenario A: concurrent identical resolution ---"
run_resolve_session "$TMP/a1.log" "C4F1_A1" "$AUTH_A" "$CONF_A" "ACCEPT_REMOTE" "$OWNER_A" "C4.1f concurrent identical decision" 2 &
PID_A1=$!
wait_for_output "$TMP/a1.log" '"success": true' || { echo "FAIL: session A1 did not resolve in time"; cat "$TMP/a1.log" "$TMP/a1.log.err"; exit 1; }
run_resolve_session "$TMP/a2.log" "C4F1_A2" "$AUTH_A" "$CONF_A" "ACCEPT_REMOTE" "$OWNER_A" "C4.1f concurrent identical decision" 0 &
PID_A2=$!
wait_for_lock "C4F1_A2" || { echo "FAIL: no lock wait observed for A2"; exit 1; }
wait "$PID_A1"; wait "$PID_A2"
A1_JSON="$(json_out "$TMP/a1.log")"
A2_JSON="$(json_out "$TMP/a2.log")"
echo "A1 session output: $A1_JSON"
echo "A2 session output: $A2_JSON"
printf '%s\n%s\n' "$A1_JSON" "$A2_JSON" | jq -s -e '
  length == 2
  and ([.[] | select(.success == true)] | length) == 2
  and ([.[] | select(.duplicate == false)] | length) == 1
  and ([.[] | select(.duplicate == true)] | length) == 1
' >/dev/null || { echo "FAIL: Scenario A outputs"; cat "$TMP/a1.log" "$TMP/a2.log" "$TMP/a1.log.err" "$TMP/a2.log.err"; exit 1; }
check_eq "A audit events" "$(q -c "SELECT count(*) FROM public.audit_logs WHERE entity_type='sync_conflicts' AND entity_id='$CONF_A' AND action='SYNC'")" "1"
check_eq "A conflict status" "$(q -c "SELECT resolution_status FROM public.sync_conflicts WHERE id='$CONF_A'")" "ACCEPT_REMOTE"
check_eq "A category name" "$(q -c "SELECT name FROM public.categories WHERE id='$CAT_A'")" "C4.1f concurrent remote"
echo "PASS: Scenario A concurrent identical resolution serialized with one audit event"

# ===========================================================================
# Scenario B: conflict metadata changes while the resolver waits for the row.
# ===========================================================================
STORE_B="$RUN-0000-4000-8000-000000000002"
OWNER_B="$RUN-1000-4000-8000-000000000002"
AUTH_B="$RUN-2000-4000-8000-000000000002"
CAT_B="$RUN-3000-4000-8000-000000000002"
CONF_B="$RUN-4000-4000-8000-000000000002"

seed_store_user "$STORE_B" "$OWNER_B" "$AUTH_B" "C4.1f conc B" "c41f_${RUN}_b"
"${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.categories(id, store_id, name, is_active)
VALUES ('$CAT_B', '$STORE_B', 'C4.1f metadata before', TRUE);
INSERT INTO public.sync_conflicts(
  id, store_id, table_name, record_uuid, conflict_type,
  local_record_json, remote_record_json, resolution_status
) VALUES (
  '$CONF_B', '$STORE_B', 'categories', '$CAT_B', 'DUPLICATE',
  jsonb_build_object('id', '$CAT_B', 'store_id', '$STORE_B', 'name', 'C4.1f metadata local'),
  jsonb_build_object('id', '$CAT_B', 'store_id', '$STORE_B', 'name', 'C4.1f metadata remote'),
  'PENDING'
);
SQL

echo "--- Scenario B: changed conflict metadata during row-lock wait ---"
"${PSQL[@]}" -X -qAt >"$TMP/b_mut.log" 2>"$TMP/b_mut.log.err" <<SQL &
BEGIN;
SET LOCAL "request.jwt.claim.role" = 'service_role';
UPDATE public.sync_conflicts SET conflict_type = 'PRICE' WHERE id = '$CONF_B';
SELECT pg_sleep(2);
COMMIT;
SQL
PID_BM=$!
sleep 0.5
set +e
run_resolve_session "$TMP/b_res.log" "C4F1_B1" "$AUTH_B" "$CONF_B" "ACCEPT_REMOTE" "$OWNER_B" "C4.1f stale metadata resolution attempt" 0 &
PID_BR=$!
WAIT_B=0
if wait_for_lock "C4F1_B1"; then WAIT_B=1; fi
wait "$PID_BM"; MUT_B_STATUS=$?
wait "$PID_BR"; RES_B_STATUS=$?
set -e
echo "B mutator exit=$MUT_B_STATUS; resolver exit=$RES_B_STATUS"
echo "B resolver stderr: $(tr '\n' ' ' < "$TMP/b_res.log.err")"
if [[ "$WAIT_B" -ne 1 ]]; then
  echo "FAIL: Scenario B resolver did not wait on the conflict row lock"
  exit 1
fi
if [[ "$RES_B_STATUS" -eq 0 ]]; then
  echo "FAIL: Scenario B resolver accepted stale DUPLICATE metadata"
  cat "$TMP/b_res.log" "$TMP/b_res.log.err"
  exit 1
fi
if ! grep -q 'P0001.*requires a dedicated domain resolution workflow' "$TMP/b_res.log.err"; then
  echo "FAIL: Scenario B did not reject with the post-lock conflict_type error"
  cat "$TMP/b_res.log.err"
  exit 1
fi
check_eq "B conflict type" "$(q -c "SELECT conflict_type FROM public.sync_conflicts WHERE id='$CONF_B'")" "PRICE"
check_eq "B conflict status" "$(q -c "SELECT resolution_status FROM public.sync_conflicts WHERE id='$CONF_B'")" "PENDING"
check_eq "B category name" "$(q -c "SELECT name FROM public.categories WHERE id='$CAT_B'")" "C4.1f metadata before"
check_eq "B audit events" "$(q -c "SELECT count(*) FROM public.audit_logs WHERE entity_type='sync_conflicts' AND entity_id='$CONF_B' AND action='SYNC'")" "0"
echo "PASS: Scenario B used post-lock conflict_type and rejected stale DUPLICATE decision"

# ===========================================================================
# Scenario C: concurrent application of the same Outbox row.
# ===========================================================================
STORE_C="$RUN-0000-4000-8000-000000000003"
OWNER_C="$RUN-1000-4000-8000-000000000003"
AUTH_C="$RUN-2000-4000-8000-000000000003"
REC_C="$RUN-3000-4000-8000-000000000003"
KEY_C="$RUN-5000-4000-8000-000000000003"

seed_store_user "$STORE_C" "$OWNER_C" "$AUTH_C" "C4.1f conc C" "c41f_${RUN}_c"
DEVICE_C_JSON="$(register_device "$AUTH_C" "$OWNER_C" "C4.1f conc C device")"
DEVICE_C="$(jq -r '.device_id' <<<"$DEVICE_C_JSON")"
TOKEN_C="$(jq -r '.device_token' <<<"$DEVICE_C_JSON")"
OUT_C="$(create_outbox "$AUTH_C" "$STORE_C" "$DEVICE_C" "$TOKEN_C" "$REC_C" "$KEY_C" \
  "jsonb_build_object('id','$REC_C','store_id','$STORE_C','name','C4.1f concurrent outbox','is_active',true)")"
[[ -n "$OUT_C" && "$OUT_C" != "null" ]] || { echo "FAIL: could not create store C outbox"; cat "$TMP/outbox.err"; exit 1; }

echo "--- Scenario C: concurrent Outbox application ---"
run_apply_session "$TMP/c1.log" "C4F1_C1" "$AUTH_C" "$OUT_C" "$DEVICE_C" "$TOKEN_C" 2 &
PID_C1=$!
wait_for_output "$TMP/c1.log" '"success": true' || { echo "FAIL: session C1 did not apply in time"; cat "$TMP/c1.log" "$TMP/c1.log.err"; exit 1; }
run_apply_session "$TMP/c2.log" "C4F1_C2" "$AUTH_C" "$OUT_C" "$DEVICE_C" "$TOKEN_C" 0 &
PID_C2=$!
wait_for_lock "C4F1_C2" || { echo "FAIL: no lock wait observed for C2"; exit 1; }
wait "$PID_C1"; wait "$PID_C2"
C1_JSON="$(json_out "$TMP/c1.log")"
C2_JSON="$(json_out "$TMP/c2.log")"
echo "C1 session output: $C1_JSON"
echo "C2 session output: $C2_JSON"
printf '%s\n%s\n' "$C1_JSON" "$C2_JSON" | jq -s -e '
  length == 2
  and ([.[] | select(.success == true)] | length) == 2
  and ([.[] | select(.duplicate == true)] | length) == 1
' >/dev/null || { echo "FAIL: Scenario C outputs"; exit 1; }
check_eq "C category count" "$(q -c "SELECT count(*) FROM public.categories WHERE id='$REC_C'")" "1"
check_eq "C outbox status" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_C'")" "SYNCED/0"
check_eq "C processed_operations count" "$(q -c "SELECT count(*) FROM public.processed_operations WHERE store_id='$STORE_C' AND operation_id='$KEY_C'")" "1"
echo "PASS: Scenario C concurrent Outbox application applied once and replayed idempotently"

# ===========================================================================
# Scenario D1: Outbox row deleted during lock wait; lazy counter row removed.
# ===========================================================================
STORE_D="$RUN-0000-4000-8000-000000000004"
OWNER_D="$RUN-1000-4000-8000-000000000004"
AUTH_D="$RUN-2000-4000-8000-000000000004"
REC_D="$RUN-3000-4000-8000-000000000004"
KEY_D="$RUN-5000-4000-8000-000000000004"

seed_store_user "$STORE_D" "$OWNER_D" "$AUTH_D" "C4.1f conc D" "c41f_${RUN}_d"
DEVICE_D_JSON="$(register_device "$AUTH_D" "$OWNER_D" "C4.1f conc D device")"
DEVICE_D="$(jq -r '.device_id' <<<"$DEVICE_D_JSON")"
TOKEN_D="$(jq -r '.device_token' <<<"$DEVICE_D_JSON")"
OUT_D="$(create_outbox "$AUTH_D" "$STORE_D" "$DEVICE_D" "$TOKEN_D" "$REC_D" "$KEY_D" \
  "jsonb_build_object('id','$REC_D','store_id','$STORE_D','name','C4.1f deleted outbox','is_active',true)")"
q -c "DELETE FROM public.store_sync_counters WHERE store_id='$STORE_D'" >/dev/null
check_eq "D1 counter absent before" "$(q -c "SELECT count(*) FROM public.store_sync_counters WHERE store_id='$STORE_D'")" "0"

echo "--- Scenario D1: Outbox deleted during lock wait ---"
"${PSQL[@]}" -X -qAt >"$TMP/d1_mut.log" 2>"$TMP/d1_mut.log.err" <<SQL &
BEGIN;
SET LOCAL "request.jwt.claim.role" = 'service_role';
DELETE FROM public.sync_outbox WHERE id = '$OUT_D';
SELECT pg_sleep(2);
COMMIT;
SQL
PID_D1M=$!
sleep 0.5
run_apply_session "$TMP/d1_res.log" "C4F1_D1" "$AUTH_D" "$OUT_D" "$DEVICE_D" "$TOKEN_D" 0 &
PID_D1R=$!
WAIT_D1=0
if wait_for_lock "C4F1_D1"; then WAIT_D1=1; fi
wait "$PID_D1M"; wait "$PID_D1R"
D1_JSON="$(json_out "$TMP/d1_res.log")"
echo "D1 resolver output: $D1_JSON"
[[ "$WAIT_D1" -eq 1 ]] || { echo "FAIL: Scenario D1 resolver did not wait on the deleted row"; exit 1; }
printf '%s\n' "$D1_JSON" | jq -e '.success == false and .error == "Outbox entry not found"' >/dev/null || {
  echo "FAIL: Scenario D1 result"; cat "$TMP/d1_res.log" "$TMP/d1_res.log.err"; exit 1; }
check_eq "D1 outbox rows" "$(q -c "SELECT count(*) FROM public.sync_outbox WHERE store_id='$STORE_D'")" "0"
check_eq "D1 lazy counter rows" "$(q -c "SELECT count(*) FROM public.store_sync_counters WHERE store_id='$STORE_D'")" "0"
check_eq "D1 created category rows" "$(q -c "SELECT count(*) FROM public.categories WHERE id='$REC_D'")" "0"
echo "PASS: Scenario D1 returned NOT FOUND and removed the lazily created counter row"

# ===========================================================================
# Scenario D2: Outbox device_id changes during lock wait.
# ===========================================================================
STORE_E="$RUN-0000-4000-8000-000000000005"
OWNER_E="$RUN-1000-4000-8000-000000000005"
AUTH_E="$RUN-2000-4000-8000-000000000005"
REC_E="$RUN-3000-4000-8000-000000000005"
KEY_E="$RUN-5000-4000-8000-000000000005"

seed_store_user "$STORE_E" "$OWNER_E" "$AUTH_E" "C4.1f conc E" "c41f_${RUN}_e"
DEVICE_E_JSON="$(register_device "$AUTH_E" "$OWNER_E" "C4.1f conc E device")"
DEVICE_E="$(jq -r '.device_id' <<<"$DEVICE_E_JSON")"
TOKEN_E="$(jq -r '.device_token' <<<"$DEVICE_E_JSON")"
OUT_E="$(create_outbox "$AUTH_E" "$STORE_E" "$DEVICE_E" "$TOKEN_E" "$REC_E" "$KEY_E" \
  "jsonb_build_object('id','$REC_E','store_id','$STORE_E','name','C4.1f changed device','is_active',true)")"

DEVICE_E2_JSON="$(register_device "$AUTH_E" "$OWNER_E" "C4.1f conc E second device")"
DEVICE_E2="$(jq -r '.device_id' <<<"$DEVICE_E2_JSON")"
q -c "DELETE FROM public.store_sync_counters WHERE store_id='$STORE_E'" >/dev/null
echo "--- Scenario D2: Outbox device_id changed during lock wait ---"
"${PSQL[@]}" -X -qAt >"$TMP/d2_mut.log" 2>"$TMP/d2_mut.log.err" <<SQL &
BEGIN;
SET LOCAL "request.jwt.claim.role" = 'service_role';
UPDATE public.sync_outbox
   SET device_id = '$DEVICE_E2'
 WHERE id = '$OUT_E';
SELECT pg_sleep(2);
COMMIT;
SQL
PID_D2M=$!
sleep 0.5
set +e
run_apply_session "$TMP/d2_res.log" "C4F1_D2" "$AUTH_E" "$OUT_E" "$DEVICE_E" "$TOKEN_E" 0 &
PID_D2R=$!
WAIT_D2=0
if wait_for_lock "C4F1_D2"; then WAIT_D2=1; fi
wait "$PID_D2M"; wait "$PID_D2R"; RES_D2_STATUS=$?
set -e
echo "D2 resolver exit=$RES_D2_STATUS; stderr: $(tr '\n' ' ' < "$TMP/d2_res.log.err")"
[[ "$WAIT_D2" -eq 1 ]] || { echo "FAIL: Scenario D2 resolver did not wait on the Outbox row"; exit 1; }
[[ "$RES_D2_STATUS" -ne 0 ]] || { echo "FAIL: Scenario D2 accepted changed device_id"; exit 1; }
grep -q 'P0001.*Outbox entry identity changed during processing' "$TMP/d2_res.log.err" || {
  echo "FAIL: Scenario D2 unexpected error"; cat "$TMP/d2_res.log.err"; exit 1; }
check_eq "D2 outbox status" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_E'")" "PENDING/0"
check_eq "D2 created category rows" "$(q -c "SELECT count(*) FROM public.categories WHERE id='$REC_E'")" "0"
check_eq "D2 counter rows after rollback" "$(q -c "SELECT count(*) FROM public.store_sync_counters WHERE store_id='$STORE_E'")" "0"
echo "PASS: Scenario D2 rejected changed device_id after the Outbox row lock"

# ===========================================================================
# Scenario D3: Outbox payload changes during lock wait (hash mismatch).
# ===========================================================================
STORE_F="$RUN-0000-4000-8000-000000000006"
OWNER_F="$RUN-1000-4000-8000-000000000006"
AUTH_F="$RUN-2000-4000-8000-000000000006"
REC_F="$RUN-3000-4000-8000-000000000006"
KEY_F="$RUN-5000-4000-8000-000000000006"

seed_store_user "$STORE_F" "$OWNER_F" "$AUTH_F" "C4.1f conc F" "c41f_${RUN}_f"
DEVICE_F_JSON="$(register_device "$AUTH_F" "$OWNER_F" "C4.1f conc F device")"
DEVICE_F="$(jq -r '.device_id' <<<"$DEVICE_F_JSON")"
TOKEN_F="$(jq -r '.device_token' <<<"$DEVICE_F_JSON")"
OUT_F="$(create_outbox "$AUTH_F" "$STORE_F" "$DEVICE_F" "$TOKEN_F" "$REC_F" "$KEY_F" \
  "jsonb_build_object('id','$REC_F','store_id','$STORE_F','name','C4.1f changed payload','is_active',true)")"

echo "--- Scenario D3: Outbox payload changed during lock wait ---"
"${PSQL[@]}" -X -qAt >"$TMP/d3_mut.log" 2>"$TMP/d3_mut.log.err" <<SQL &
BEGIN;
SET LOCAL "request.jwt.claim.role" = 'service_role';
UPDATE public.sync_outbox
   SET record_json = record_json || '{"name":"C4.1f tampered payload"}'::jsonb
 WHERE id = '$OUT_F';
SELECT pg_sleep(2);
COMMIT;
SQL
PID_D3M=$!
sleep 0.5
set +e
run_apply_session "$TMP/d3_res.log" "C4F1_D3" "$AUTH_F" "$OUT_F" "$DEVICE_F" "$TOKEN_F" 0 &
PID_D3R=$!
WAIT_D3=0
if wait_for_lock "C4F1_D3"; then WAIT_D3=1; fi
wait "$PID_D3M"; wait "$PID_D3R"; RES_D3_STATUS=$?
set -e
echo "D3 resolver exit=$RES_D3_STATUS; stderr: $(tr '\n' ' ' < "$TMP/d3_res.log.err")"
[[ "$WAIT_D3" -eq 1 ]] || { echo "FAIL: Scenario D3 resolver did not wait on the Outbox row"; exit 1; }
[[ "$RES_D3_STATUS" -ne 0 ]] || { echo "FAIL: Scenario D3 accepted changed payload"; exit 1; }
grep -q 'P0001.*Outbox payload hash validation failed' "$TMP/d3_res.log.err" || {
  echo "FAIL: Scenario D3 unexpected error"; cat "$TMP/d3_res.log.err"; exit 1; }
check_eq "D3 outbox status" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_F'")" "PENDING/0"
check_eq "D3 created category rows" "$(q -c "SELECT count(*) FROM public.categories WHERE id='$REC_F'")" "0"
echo "PASS: Scenario D3 rejected changed payload after the Outbox row lock"

# ===========================================================================
# Scenario D4: Outbox table_name changes during lock wait with a valid hash.
# ===========================================================================
STORE_G="$RUN-0000-4000-8000-000000000007"
OWNER_G="$RUN-1000-4000-8000-000000000007"
AUTH_G="$RUN-2000-4000-8000-000000000007"
REC_G="$RUN-3000-4000-8000-000000000007"
KEY_G="$RUN-5000-4000-8000-000000000007"

seed_store_user "$STORE_G" "$OWNER_G" "$AUTH_G" "C4.1f conc G" "c41f_${RUN}_g"
DEVICE_G_JSON="$(register_device "$AUTH_G" "$OWNER_G" "C4.1f conc G device")"
DEVICE_G="$(jq -r '.device_id' <<<"$DEVICE_G_JSON")"
TOKEN_G="$(jq -r '.device_token' <<<"$DEVICE_G_JSON")"
OUT_G="$(create_outbox "$AUTH_G" "$STORE_G" "$DEVICE_G" "$TOKEN_G" "$REC_G" "$KEY_G" \
  "jsonb_build_object('id','$REC_G','store_id','$STORE_G','name','C4.1f changed table','is_active',true)")"

echo "--- Scenario D4: Outbox table_name changed during lock wait ---"
"${PSQL[@]}" -X -qAt >"$TMP/d4_mut.log" 2>"$TMP/d4_mut.log.err" <<SQL &
BEGIN;
SET LOCAL "request.jwt.claim.role" = 'service_role';
UPDATE public.sync_outbox
   SET table_name = 'users',
       payload_hash = encode(public.atack_digest(convert_to(jsonb_build_object(
         'store_id', store_id, 'table_name', 'users', 'operation', operation,
         'record_uuid', record_uuid, 'record', record_json
       )::text, 'UTF8'), 'sha256'), 'hex')
 WHERE id = '$OUT_G';
SELECT pg_sleep(2);
COMMIT;
SQL
PID_D4M=$!
sleep 0.5
set +e
run_apply_session "$TMP/d4_res.log" "C4F1_D4" "$AUTH_G" "$OUT_G" "$DEVICE_G" "$TOKEN_G" 0 &
PID_D4R=$!
WAIT_D4=0
if wait_for_lock "C4F1_D4"; then WAIT_D4=1; fi
wait "$PID_D4M"; wait "$PID_D4R"; RES_D4_STATUS=$?
set -e
echo "D4 resolver exit=$RES_D4_STATUS; stderr: $(tr '\n' ' ' < "$TMP/d4_res.log.err")"
[[ "$WAIT_D4" -eq 1 ]] || { echo "FAIL: Scenario D4 resolver did not wait on the Outbox row"; exit 1; }
[[ "$RES_D4_STATUS" -ne 0 ]] || { echo "FAIL: Scenario D4 accepted changed table_name"; exit 1; }
grep -q 'P0001.*Table users is not enabled for generic Push' "$TMP/d4_res.log.err" || {
  echo "FAIL: Scenario D4 unexpected error"; cat "$TMP/d4_res.log.err"; exit 1; }
check_eq "D4 outbox status" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_G'")" "PENDING/0"
check_eq "D4 created category rows" "$(q -c "SELECT count(*) FROM public.categories WHERE id='$REC_G'")" "0"
echo "PASS: Scenario D4 rejected changed table_name after the Outbox row lock"

echo "PASS: C4.1 final two-session concurrency regression"
