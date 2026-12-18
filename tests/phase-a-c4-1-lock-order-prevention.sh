#!/usr/bin/env bash
# Phase A / C4.1 technical closure verification: lock ordering and deadlock
# prevention. Uses two real PostgreSQL sessions per scenario and records the
# database-side evidence:
#   - session backend PIDs
#   - pg_stat_activity lock wait and blocking PIDs
#   - pg_locks entries held by each session at the wait point
#   - final session results, Outbox/conflict/target-row states and SQLSTATE 40P01
#
# Scenarios:
#   1  Two distinct Outbox operations for the same store.
#   2A Outbox first, commercial RPC using _claim_business_operation second.
#   2B Commercial RPC first, Outbox second.
#   3  Negative control: deliberately reversed lock order must produce a real
#      SQLSTATE 40P01 deadlock (not a timeout).
#
# The script creates its own fixtures in the target test database. It does not
# modify migrations, existing tests, project data, Production or Staging.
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
#     bash tests/phase-a-c4-1-lock-order-prevention.sh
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
pid_from_log() { sed -n 's/^C41_SESSION_PID=//p' "$1" | head -n1; }
check_eq() {
  local label="$1" got="$2" want="$3"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $label (got='$got' want='$want')"
    exit 1
  fi
  echo "CHECK: $label = $got"
}
wait_for_output() {
  local log="$1" pattern="$2" i
  for i in $(seq 1 300); do
    if grep -q "$pattern" "$log" 2>/dev/null; then return 0; fi
    sleep 0.05
  done
  return 1
}
wait_for_marker_lock() {
  local marker="$1" i row
  for i in $(seq 1 300); do
    row="$(q -c "SELECT COALESCE(json_agg(json_build_object(
      'pid', pid, 'state', state, 'wait_event_type', wait_event_type,
      'wait_event', wait_event, 'blocking_pids', pg_blocking_pids(pid),
      'query', left(query, 160)) ORDER BY pid), '[]'::json)
      FROM pg_stat_activity
      WHERE datname = current_database()
        AND pid <> pg_backend_pid()
        AND wait_event_type = 'Lock'
        AND query LIKE '%${marker}%'" 2>/dev/null || true)"
    if [[ -n "$row" && "$row" != "[]" ]]; then
      echo "LOCK_WAIT marker=${marker} evidence=${row}"
      LAST_LOCK_WAIT="$row"
      return 0
    fi
    sleep 0.05
  done
  return 1
}
wait_for_two_blocked() { # label pid_a pid_b
  local label="$1" pa="$2" pb="$3" i row count
  for i in $(seq 1 300); do
    row="$(q -c "SELECT COALESCE(json_agg(json_build_object(
      'pid', pid, 'state', state, 'wait_event_type', wait_event_type,
      'wait_event', wait_event, 'blocking_pids', pg_blocking_pids(pid),
      'query', left(query, 200)) ORDER BY pid), '[]'::json)
      FROM pg_stat_activity
      WHERE datname = current_database()
        AND pid IN (${pa}, ${pb})
        AND wait_event_type = 'Lock'" 2>/dev/null || true)"
    count="$(jq 'length' <<<"$row" 2>/dev/null || echo 0)"
    if [[ "$count" -ge 2 ]]; then
      echo "LOCK_WAIT label=${label} evidence=${row}"
      LAST_LOCK_WAIT="$row"
      return 0
    fi
    sleep 0.02
  done
  return 1
}
capture_locks() { # label pid_a pid_b
  local label="$1" pa="$2" pb="$3" row
  row="$(q -c "SELECT COALESCE(json_agg(json_build_object(
      'pid', l.pid, 'locktype', l.locktype, 'relation', c.relname,
      'mode', l.mode, 'granted', l.granted,
      'transactionid', l.transactionid) ORDER BY l.pid, l.locktype, l.mode), '[]'::json)
    FROM pg_locks l
    LEFT JOIN pg_class c ON c.oid = l.relation
    LEFT JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE l.pid IN (${pa}, ${pb})
      AND (
        l.locktype IN ('transactionid', 'tuple')
        OR (
          n.nspname = 'public'
          AND c.relkind = 'r'
          AND c.relname IN (
            'store_sync_counters', 'sync_outbox', 'sync_conflicts',
            'categories', 'products', 'processed_operations',
            'sync_log', 'audit_logs', 'tombstones', 'devices'
          )
        )
      )")"
  echo "LOCKS label=${label} evidence=${row}"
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
create_outbox() { # auth store device token table op record key payload_expr
  "${PSQL[@]}" -X -qAt >"$TMP/outbox.json" 2>"$TMP/outbox.err" <<SQL
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$1';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT public.create_outbox_entry(
  '$2', '$3', '$5', '$6', '$7', '$8', $9, '$4'
)::text;
COMMIT;
SQL
  grep -E '^[0-9a-f-]{36}$' "$TMP/outbox.json" | tail -n1
}
seed_product() { # store product name price
  "${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.products(id, store_id, name, primary_unit_id, cost_price, default_sale_price, is_active)
VALUES ('$2', '$1', '$3', 'pcs', 5.0000, $4, TRUE);
SQL
}

echo "=== C4.1 lock-order verification ==="
echo "ENV postgres=$(q -c 'SELECT version()')"
echo "ENV pgcrypto=$(q -c "SELECT e.extversion || ' schema=' || n.nspname FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace WHERE e.extname='pgcrypto'")"
echo "ENV pgcrypto_digest_abc=$(q -c "SELECT encode(extensions.digest(convert_to('abc','UTF8'),'sha256'),'hex')")"
echo "ENV atack_digest_abc=$(q -c "SELECT encode(public.atack_digest(convert_to('abc','UTF8'),'sha256'),'hex')")"
echo "ENV database=${PGDATABASE} host=${PGHOST} port=${PGPORT}"

RUN="$(q -c "SELECT substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)")"
echo "RUN prefix=${RUN}"

# ===========================================================================
# Scenario 1: two distinct Outbox operations for the same store.
# ===========================================================================
STORE_1="$RUN-0000-4000-8000-000000000001"
OWNER_1="$RUN-1000-4000-8000-000000000001"
AUTH_1="$RUN-2000-4000-8000-000000000001"
REC_1A="$RUN-3000-4000-8000-000000000011"
REC_1B="$RUN-3000-4000-8000-000000000012"
KEY_1A="$RUN-5000-4000-8000-000000000011"
KEY_1B="$RUN-5000-4000-8000-000000000012"

seed_store_user "$STORE_1" "$OWNER_1" "$AUTH_1" "C4.1 LP S1" "c41lp_${RUN}_s1"
DEV_1_JSON="$(register_device "$AUTH_1" "$OWNER_1" "C4.1 LP S1 device")"
DEV_1="$(jq -r '.device_id' <<<"$DEV_1_JSON")"
TOKEN_1="$(jq -r '.device_token' <<<"$DEV_1_JSON")"
OUT_1A="$(create_outbox "$AUTH_1" "$STORE_1" "$DEV_1" "$TOKEN_1" "categories" "INSERT" "$REC_1A" "$KEY_1A" \
  "jsonb_build_object('id','$REC_1A','store_id','$STORE_1','name','C4.1 LP op A','is_active',true)")"
OUT_1B="$(create_outbox "$AUTH_1" "$STORE_1" "$DEV_1" "$TOKEN_1" "categories" "INSERT" "$REC_1B" "$KEY_1B" \
  "jsonb_build_object('id','$REC_1B','store_id','$STORE_1','name','C4.1 LP op B','is_active',true)")"
[[ -n "$OUT_1A" && -n "$OUT_1B" ]] || { echo "FAIL: could not create Scenario 1 Outbox rows"; cat "$TMP/outbox.err"; exit 1; }

echo "--- Scenario 1: two distinct Outbox operations, same store ---"
echo "SCENARIO 1 outbox_a=${OUT_1A} outbox_b=${OUT_1B}"
"${PSQL[@]}" -X -qAt >"$TMP/s1a.log" 2>"$TMP/s1a.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$AUTH_1';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT /* C41_LP_S1_A */ public.apply_outbox_operation('$OUT_1A', '$DEV_1', '$TOKEN_1')::text;
SELECT pg_sleep(1.5);
COMMIT;
SQL
PID_1A=$!
wait_for_output "$TMP/s1a.log" '"success": true' || { echo "FAIL: S1 session A did not finish apply before sleep"; cat "$TMP/s1a.log" "$TMP/s1a.err"; exit 1; }
"${PSQL[@]}" -X -qAt >"$TMP/s1b.log" 2>"$TMP/s1b.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$AUTH_1';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT /* C41_LP_S1_B */ public.apply_outbox_operation('$OUT_1B', '$DEV_1', '$TOKEN_1')::text;
COMMIT;
SQL
PID_1B=$!
wait_for_marker_lock "C41_LP_S1_B" || { echo "FAIL: S1 session B did not wait on a lock"; kill "$PID_1A" "$PID_1B" 2>/dev/null || true; exit 1; }
S1B_PID="$(jq -r '.[0].pid' <<<"$LAST_LOCK_WAIT")"
S1A_PID="$(jq -r '.[0].blocking_pids[0]' <<<"$LAST_LOCK_WAIT")"
S1A_LOG_PID="$(pid_from_log "$TMP/s1a.log")"
S1B_LOG_PID="$(pid_from_log "$TMP/s1b.log")"
echo "SCENARIO 1 session_a_pid=${S1A_PID} (log=${S1A_LOG_PID}) session_b_pid=${S1B_PID} (log=${S1B_LOG_PID})"
capture_locks "S1" "$S1A_PID" "$S1B_PID"
wait "$PID_1A"; wait "$PID_1B"
S1A_JSON="$(json_out "$TMP/s1a.log")"
S1B_JSON="$(json_out "$TMP/s1b.log")"
echo "SCENARIO 1 result_a=${S1A_JSON}"
echo "SCENARIO 1 result_b=${S1B_JSON}"
S1_DEADLOCK=0
if grep -q '40P01' "$TMP/s1a.err" "$TMP/s1b.err"; then S1_DEADLOCK=1; fi
echo "SCENARIO 1 sqlstate_40P01=${S1_DEADLOCK}"
[[ "$S1_DEADLOCK" -eq 0 ]] || { echo "FAIL: Scenario 1 produced 40P01"; cat "$TMP/s1a.err" "$TMP/s1b.err"; exit 1; }
printf '%s\n%s\n' "$S1A_JSON" "$S1B_JSON" | jq -s -e '
  length == 2 and ([.[] | select(.success == true)] | length) == 2
' >/dev/null || { echo "FAIL: Scenario 1 outputs"; cat "$TMP/s1a.log" "$TMP/s1b.log"; exit 1; }
[[ "$S1A_PID" == "$S1A_LOG_PID" && "$S1B_PID" == "$S1B_LOG_PID" ]] || { echo "FAIL: Scenario 1 pid mismatch"; exit 1; }
check_eq "S1 outbox A" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_1A'")" "SYNCED/0"
check_eq "S1 outbox B" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_1B'")" "SYNCED/0"
check_eq "S1 target rows" "$(q -c "SELECT count(*) FROM public.categories WHERE id IN ('$REC_1A','$REC_1B') AND store_id='$STORE_1'")" "2"
check_eq "S1 processed operations" "$(q -c "SELECT count(*) FROM public.processed_operations WHERE store_id='$STORE_1' AND operation_id IN ('$KEY_1A','$KEY_1B')")" "2"
check_eq "S1 counter rows" "$(q -c "SELECT count(*) FROM public.store_sync_counters WHERE store_id='$STORE_1'")" "1"
echo "PASS: Scenario 1 two distinct Outbox operations serialized through the store counter"

# ===========================================================================
# Scenario 2A: Outbox first; commercial RPC using _claim_business_operation
# waits for the same store. Both paths touch the same product row.
# ===========================================================================
STORE_2A="$RUN-0000-4000-8000-000000000002"
OWNER_2A="$RUN-1000-4000-8000-000000000002"
AUTH_2A="$RUN-2000-4000-8000-000000000002"
PROD_2A="$RUN-3000-4000-8000-000000000021"
REC_2A="$PROD_2A"
KEY_2A="$RUN-5000-4000-8000-000000000021"
OP_2A="$RUN-6000-4000-8000-000000000021"

seed_store_user "$STORE_2A" "$OWNER_2A" "$AUTH_2A" "C4.1 LP S2A" "c41lp_${RUN}_s2a"
seed_product "$STORE_2A" "$PROD_2A" "C4.1 LP product before 2A" "10.0000"
DEV_2A_JSON="$(register_device "$AUTH_2A" "$OWNER_2A" "C4.1 LP S2A device")"
DEV_2A="$(jq -r '.device_id' <<<"$DEV_2A_JSON")"
TOKEN_2A="$(jq -r '.device_token' <<<"$DEV_2A_JSON")"
OUT_2A="$(create_outbox "$AUTH_2A" "$STORE_2A" "$DEV_2A" "$TOKEN_2A" "products" "UPDATE" "$REC_2A" "$KEY_2A" \
  "jsonb_build_object('id','$REC_2A','store_id','$STORE_2A','name','C4.1 LP outbox renamed 2A')")"
[[ -n "$OUT_2A" ]] || { echo "FAIL: could not create Scenario 2A Outbox row"; cat "$TMP/outbox.err"; exit 1; }
RPC_PAYLOAD_2A="{\"id\":\"$PROD_2A\",\"expected_default_sale_price\":\"10.0000\",\"default_sale_price\":\"12.5000\"}"

echo "--- Scenario 2A: Outbox first, commercial RPC second, same store/product ---"
echo "SCENARIO 2A outbox=${OUT_2A} product=${PROD_2A} rpc_operation=${OP_2A}"
"${PSQL[@]}" -X -qAt >"$TMP/s2a_a.log" 2>"$TMP/s2a_a.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$AUTH_2A';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT /* C41_LP_S2A_A */ public.apply_outbox_operation('$OUT_2A', '$DEV_2A', '$TOKEN_2A')::text;
SELECT pg_sleep(1.5);
COMMIT;
SQL
PID_2AA=$!
wait_for_output "$TMP/s2a_a.log" '"success": true' || { echo "FAIL: S2A Outbox session did not finish apply"; cat "$TMP/s2a_a.log" "$TMP/s2a_a.err"; exit 1; }
"${PSQL[@]}" -X -qAt >"$TMP/s2a_b.log" 2>"$TMP/s2a_b.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$AUTH_2A';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT /* C41_LP_S2A_B */ public.process_product_price_update(
  '$STORE_2A', '$OP_2A', '$RPC_PAYLOAD_2A'::jsonb, '$DEV_2A', '$TOKEN_2A'
)::text;
COMMIT;
SQL
PID_2AB=$!
wait_for_marker_lock "C41_LP_S2A_B" || { echo "FAIL: S2A commercial RPC did not wait on a lock"; kill "$PID_2AA" "$PID_2AB" 2>/dev/null || true; exit 1; }
S2AB_PID="$(jq -r '.[0].pid' <<<"$LAST_LOCK_WAIT")"
S2AA_PID="$(jq -r '.[0].blocking_pids[0]' <<<"$LAST_LOCK_WAIT")"
S2AA_LOG_PID="$(pid_from_log "$TMP/s2a_a.log")"
S2AB_LOG_PID="$(pid_from_log "$TMP/s2a_b.log")"
echo "SCENARIO 2A outbox_session_pid=${S2AA_PID} (log=${S2AA_LOG_PID}) rpc_session_pid=${S2AB_PID} (log=${S2AB_LOG_PID})"
capture_locks "S2A" "$S2AA_PID" "$S2AB_PID"
wait "$PID_2AA"; wait "$PID_2AB"
S2AA_JSON="$(json_out "$TMP/s2a_a.log")"
S2AB_JSON="$(json_out "$TMP/s2a_b.log")"
echo "SCENARIO 2A result_outbox=${S2AA_JSON}"
echo "SCENARIO 2A result_rpc=${S2AB_JSON}"
S2A_DEADLOCK=0
if grep -q '40P01' "$TMP/s2a_a.err" "$TMP/s2a_b.err"; then S2A_DEADLOCK=1; fi
echo "SCENARIO 2A sqlstate_40P01=${S2A_DEADLOCK}"
[[ "$S2A_DEADLOCK" -eq 0 ]] || { echo "FAIL: Scenario 2A produced 40P01"; cat "$TMP/s2a_a.err" "$TMP/s2a_b.err"; exit 1; }
printf '%s\n' "$S2AA_JSON" | jq -e '.success == true' >/dev/null || { echo "FAIL: Scenario 2A Outbox result"; cat "$TMP/s2a_a.log" "$TMP/s2a_a.err"; exit 1; }
printf '%s\n' "$S2AB_JSON" | jq -e '.success == true and (.replayed // false) == false' >/dev/null || { echo "FAIL: Scenario 2A RPC result"; cat "$TMP/s2a_b.log" "$TMP/s2a_b.err"; exit 1; }
[[ "$S2AA_PID" == "$S2AA_LOG_PID" && "$S2AB_PID" == "$S2AB_LOG_PID" ]] || { echo "FAIL: Scenario 2A pid mismatch"; exit 1; }
check_eq "S2A outbox status" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_2A'")" "SYNCED/0"
check_eq "S2A product name" "$(q -c "SELECT name FROM public.products WHERE id='$PROD_2A'")" "C4.1 LP outbox renamed 2A"
check_eq "S2A product price" "$(q -c "SELECT default_sale_price::text FROM public.products WHERE id='$PROD_2A'")" "12.5000"
check_eq "S2A processed operation" "$(q -c "SELECT count(*) FROM public.processed_operations WHERE store_id='$STORE_2A' AND operation_id='$OP_2A'")" "1"
echo "PASS: Scenario 2A Outbox and commercial RPC serialized on the store counter"

# ===========================================================================
# Scenario 2B: commercial RPC first; Outbox waits on the store counter.
# ===========================================================================
STORE_2B="$RUN-0000-4000-8000-000000000003"
OWNER_2B="$RUN-1000-4000-8000-000000000003"
AUTH_2B="$RUN-2000-4000-8000-000000000003"
PROD_2B="$RUN-3000-4000-8000-000000000031"
KEY_2B="$RUN-5000-4000-8000-000000000031"
OP_2B="$RUN-6000-4000-8000-000000000031"

seed_store_user "$STORE_2B" "$OWNER_2B" "$AUTH_2B" "C4.1 LP S2B" "c41lp_${RUN}_s2b"
seed_product "$STORE_2B" "$PROD_2B" "C4.1 LP product before 2B" "20.0000"
DEV_2B_JSON="$(register_device "$AUTH_2B" "$OWNER_2B" "C4.1 LP S2B device")"
DEV_2B="$(jq -r '.device_id' <<<"$DEV_2B_JSON")"
TOKEN_2B="$(jq -r '.device_token' <<<"$DEV_2B_JSON")"
OUT_2B="$(create_outbox "$AUTH_2B" "$STORE_2B" "$DEV_2B" "$TOKEN_2B" "products" "UPDATE" "$PROD_2B" "$KEY_2B" \
  "jsonb_build_object('id','$PROD_2B','store_id','$STORE_2B','name','C4.1 LP outbox renamed 2B')")"
[[ -n "$OUT_2B" ]] || { echo "FAIL: could not create Scenario 2B Outbox row"; cat "$TMP/outbox.err"; exit 1; }
RPC_PAYLOAD_2B="{\"id\":\"$PROD_2B\",\"expected_default_sale_price\":\"20.0000\",\"default_sale_price\":\"22.2500\"}"

echo "--- Scenario 2B: commercial RPC first, Outbox second, same store/product ---"
echo "SCENARIO 2B outbox=${OUT_2B} product=${PROD_2B} rpc_operation=${OP_2B}"
"${PSQL[@]}" -X -qAt >"$TMP/s2b_a.log" 2>"$TMP/s2b_a.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$AUTH_2B';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT /* C41_LP_S2B_A */ public.process_product_price_update(
  '$STORE_2B', '$OP_2B', '$RPC_PAYLOAD_2B'::jsonb, '$DEV_2B', '$TOKEN_2B'
)::text;
SELECT pg_sleep(1.5);
COMMIT;
SQL
PID_2BA=$!
wait_for_output "$TMP/s2b_a.log" '"success": true' || { echo "FAIL: S2B RPC session did not finish"; cat "$TMP/s2b_a.log" "$TMP/s2b_a.err"; exit 1; }
"${PSQL[@]}" -X -qAt >"$TMP/s2b_b.log" 2>"$TMP/s2b_b.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET LOCAL "request.jwt.claim.sub" = '$AUTH_2B';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL ROLE authenticated;
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT /* C41_LP_S2B_B */ public.apply_outbox_operation('$OUT_2B', '$DEV_2B', '$TOKEN_2B')::text;
COMMIT;
SQL
PID_2BB=$!
wait_for_marker_lock "C41_LP_S2B_B" || { echo "FAIL: S2B Outbox did not wait on a lock"; kill "$PID_2BA" "$PID_2BB" 2>/dev/null || true; exit 1; }
S2BB_PID="$(jq -r '.[0].pid' <<<"$LAST_LOCK_WAIT")"
S2BA_PID="$(jq -r '.[0].blocking_pids[0]' <<<"$LAST_LOCK_WAIT")"
S2BA_LOG_PID="$(pid_from_log "$TMP/s2b_a.log")"
S2BB_LOG_PID="$(pid_from_log "$TMP/s2b_b.log")"
echo "SCENARIO 2B rpc_session_pid=${S2BA_PID} (log=${S2BA_LOG_PID}) outbox_session_pid=${S2BB_PID} (log=${S2BB_LOG_PID})"
capture_locks "S2B" "$S2BA_PID" "$S2BB_PID"
wait "$PID_2BA"; wait "$PID_2BB"
S2BA_JSON="$(json_out "$TMP/s2b_a.log")"
S2BB_JSON="$(json_out "$TMP/s2b_b.log")"
echo "SCENARIO 2B result_rpc=${S2BA_JSON}"
echo "SCENARIO 2B result_outbox=${S2BB_JSON}"
S2B_DEADLOCK=0
if grep -q '40P01' "$TMP/s2b_a.err" "$TMP/s2b_b.err"; then S2B_DEADLOCK=1; fi
echo "SCENARIO 2B sqlstate_40P01=${S2B_DEADLOCK}"
[[ "$S2B_DEADLOCK" -eq 0 ]] || { echo "FAIL: Scenario 2B produced 40P01"; cat "$TMP/s2b_a.err" "$TMP/s2b_b.err"; exit 1; }
printf '%s\n' "$S2BA_JSON" | jq -e '.success == true and (.replayed // false) == false' >/dev/null || { echo "FAIL: Scenario 2B RPC result"; cat "$TMP/s2b_a.log" "$TMP/s2b_a.err"; exit 1; }
printf '%s\n' "$S2BB_JSON" | jq -e '.success == true' >/dev/null || { echo "FAIL: Scenario 2B Outbox result"; cat "$TMP/s2b_b.log" "$TMP/s2b_b.err"; exit 1; }
[[ "$S2BA_PID" == "$S2BA_LOG_PID" && "$S2BB_PID" == "$S2BB_LOG_PID" ]] || { echo "FAIL: Scenario 2B pid mismatch"; exit 1; }
check_eq "S2B outbox status" "$(q -c "SELECT status || '/' || retry_count FROM public.sync_outbox WHERE id='$OUT_2B'")" "SYNCED/0"
check_eq "S2B product name" "$(q -c "SELECT name FROM public.products WHERE id='$PROD_2B'")" "C4.1 LP outbox renamed 2B"
check_eq "S2B product price" "$(q -c "SELECT default_sale_price::text FROM public.products WHERE id='$PROD_2B'")" "22.2500"
check_eq "S2B processed operation" "$(q -c "SELECT count(*) FROM public.processed_operations WHERE store_id='$STORE_2B' AND operation_id='$OP_2B'")" "1"
echo "PASS: Scenario 2B commercial RPC and Outbox serialized on the store counter"

# ===========================================================================
# Scenario 3: negative control. Deliberately reverse the lock order:
#   session A: store_sync_counters -> categories row
#   session B: categories row -> store_sync_counters
# The harness must observe a real SQLSTATE 40P01 deadlock, not a timeout.
# ===========================================================================
STORE_3="$RUN-0000-4000-8000-000000000004"
CAT_3="$RUN-3000-4000-8000-000000000041"
"${PSQL[@]}" -q >/dev/null <<SQL
INSERT INTO public.stores(id, name) VALUES ('$STORE_3', 'C4.1 LP S3 negative control');
INSERT INTO public.store_sync_counters(store_id, last_cursor) VALUES ('$STORE_3', 0)
ON CONFLICT (store_id) DO NOTHING;
INSERT INTO public.categories(id, store_id, name, is_active)
VALUES ('$CAT_3', '$STORE_3', 'C4.1 LP negative before', TRUE);
SQL

echo "--- Scenario 3: negative control, deliberately reversed lock order ---"
"${PSQL[@]}" -X -qAt >"$TMP/s3a.log" 2>"$TMP/s3a.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET lock_timeout = 0;
SET statement_timeout = 0;
SET deadlock_timeout = '2s';
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT 1 FROM public.store_sync_counters WHERE store_id='$STORE_3' FOR UPDATE;
SELECT 'C41_COUNTER_LOCKED=' || pg_backend_pid();
SELECT pg_sleep(1.0);
UPDATE public.categories SET name='C4.1 LP negative A update' WHERE id='$CAT_3' AND store_id='$STORE_3';
COMMIT;
SQL
PID_3A=$!
wait_for_output "$TMP/s3a.log" 'C41_COUNTER_LOCKED=' || { echo "FAIL: S3 session A did not lock the counter"; kill "$PID_3A" 2>/dev/null || true; exit 1; }
"${PSQL[@]}" -X -qAt >"$TMP/s3b.log" 2>"$TMP/s3b.err" <<SQL &
\set VERBOSITY verbose
BEGIN;
SET lock_timeout = 0;
SET statement_timeout = 0;
SET deadlock_timeout = '2s';
SELECT 'C41_SESSION_PID=' || pg_backend_pid();
SELECT 1 FROM public.categories WHERE id='$CAT_3' AND store_id='$STORE_3' FOR UPDATE;
SELECT 'C41_TARGET_LOCKED=' || pg_backend_pid();
SELECT pg_sleep(1.0);
SELECT 1 FROM public.store_sync_counters WHERE store_id='$STORE_3' FOR UPDATE;
COMMIT;
SQL
PID_3B=$!
wait_for_output "$TMP/s3b.log" 'C41_TARGET_LOCKED=' || { echo "FAIL: S3 session B did not lock the target row"; kill "$PID_3A" "$PID_3B" 2>/dev/null || true; exit 1; }
S3A_PID="$(pid_from_log "$TMP/s3a.log")"
S3B_PID="$(pid_from_log "$TMP/s3b.log")"
echo "SCENARIO 3 session_a_pid=${S3A_PID} session_b_pid=${S3B_PID}"
if ! wait_for_two_blocked "S3" "$S3A_PID" "$S3B_PID"; then
  echo "FAIL: Scenario 3 did not reach the mutual lock-wait state"
  cat "$TMP/s3a.log" "$TMP/s3a.err" "$TMP/s3b.log" "$TMP/s3b.err"
  exit 1
fi
capture_locks "S3" "$S3A_PID" "$S3B_PID"
set +e
wait "$PID_3A"; S3A_STATUS=$?
wait "$PID_3B"; S3B_STATUS=$?
set -e
echo "SCENARIO 3 session_a_exit=${S3A_STATUS} session_b_exit=${S3B_STATUS}"
echo "SCENARIO 3 session_a_stderr=$(tr '\n' ' ' < "$TMP/s3a.err")"
echo "SCENARIO 3 session_b_stderr=$(tr '\n' ' ' < "$TMP/s3b.err")"

VICTIM=""
if [[ "$S3A_STATUS" -ne 0 && "$S3B_STATUS" -eq 0 ]]; then VICTIM="session_a"; fi
if [[ "$S3B_STATUS" -ne 0 && "$S3A_STATUS" -eq 0 ]]; then VICTIM="session_b"; fi
if [[ -z "$VICTIM" ]]; then
  echo "FAIL: Scenario 3 did not have exactly one deadlock victim"
  exit 1
fi
VICTIM_ERR="$TMP/s3a.err"
if [[ "$VICTIM" == "session_b" ]]; then VICTIM_ERR="$TMP/s3b.err"; fi
if grep -Eiq 'statement timeout|lock timeout|canceling statement' "$TMP/s3a.err" "$TMP/s3b.err"; then
  echo "FAIL: Scenario 3 failure was a timeout/cancel, not a deadlock"
  cat "$TMP/s3a.err" "$TMP/s3b.err"
  exit 1
fi
if ! grep -q '40P01' "$VICTIM_ERR" || ! grep -Eiq 'deadlock detected' "$VICTIM_ERR"; then
  echo "FAIL: Scenario 3 victim did not report SQLSTATE 40P01 deadlock detected"
  cat "$VICTIM_ERR"
  exit 1
fi
S3_SQLSTATE="$(grep -oE '40P01' "$VICTIM_ERR" | head -n1)"
echo "SCENARIO 3 victim=${VICTIM} sqlstate_40P01=${S3_SQLSTATE} deadlock_detected=true"
if [[ "$VICTIM" == "session_a" ]]; then
  check_eq "S3 final category name" "$(q -c "SELECT name FROM public.categories WHERE id='$CAT_3'")" "C4.1 LP negative before"
else
  check_eq "S3 final category name" "$(q -c "SELECT name FROM public.categories WHERE id='$CAT_3'")" "C4.1 LP negative A update"
fi
echo "PASS: Scenario 3 negative control detected a genuine SQLSTATE 40P01 deadlock"

echo "PASS: C4.1 lock-order and deadlock-prevention verification"
