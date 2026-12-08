#!/usr/bin/env bash
set -euo pipefail
: "${PGPASSWORD:?PGPASSWORD must be set}"
PSQL=(psql -h localhost -U postgres -d atack_plus_test -v ON_ERROR_STOP=1)
store_id="10000000-0000-4000-8000-000000000001"
auth_user="20000000-0000-4000-8000-000000000001"
app_user="30000000-0000-4000-8000-000000000001"
tmpdir="$(mktemp -d)"

cleanup() {
  "${PSQL[@]}" >/dev/null 2>&1 <<'SQL' || true
DROP TRIGGER IF EXISTS trg_test_outbox_real_deadlock ON public.categories;
DROP FUNCTION IF EXISTS public.atack_plus_test_outbox_real_deadlock();
DROP TABLE IF EXISTS public._batch2a_deadlock_locks;
SQL
  rm -rf "$tmpdir"
}
trap cleanup EXIT

# The first-lock table is deliberately isolated from Change Log and audit triggers.
# Recreate it so a stale table from an interrupted prior run cannot affect the test.
"${PSQL[@]}" <<'SQL'
DROP TABLE IF EXISTS public._batch2a_deadlock_locks;
CREATE TABLE public._batch2a_deadlock_locks(id integer PRIMARY KEY);
INSERT INTO public._batch2a_deadlock_locks(id) VALUES (1),(2);

DO $check$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid = 'public._batch2a_deadlock_locks'::regclass
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'Scratch deadlock lock table unexpectedly has user triggers';
  END IF;
END;
$check$;

CREATE OR REPLACE FUNCTION public.atack_plus_test_outbox_real_deadlock()
RETURNS trigger LANGUAGE plpgsql AS $test$
DECLARE
  v_order text := current_setting('atack_plus.deadlock_order', true);
  v_arrived integer;
  v_wait integer := 0;
  v_diag text;
BEGIN
  -- Recovery and unrelated inserts must pass through without acquiring test locks.
  IF v_order IS NULL OR v_order = '' THEN
    RETURN NEW;
  END IF;

  IF v_order = 'A' THEN
    UPDATE public._batch2a_deadlock_locks SET id = id WHERE id = 1;
  ELSIF v_order = 'B' THEN
    UPDATE public._batch2a_deadlock_locks SET id = id WHERE id = 2;
  ELSE
    RAISE EXCEPTION 'Invalid deadlock order marker: %', v_order;
  END IF;

  -- Both sessions must hold distinct first row locks before requesting the other.
  PERFORM pg_advisory_xact_lock_shared(987654321::bigint);
  LOOP
    SELECT count(*) INTO v_arrived
    FROM pg_locks
    WHERE locktype = 'advisory'
      AND classid = 0
      AND objid = 987654321
      AND objsubid = 1
      AND mode = 'ShareLock'
      AND granted;
    EXIT WHEN v_arrived >= 2;

    v_wait := v_wait + 1;
    IF v_wait >= 600 THEN
      SELECT string_agg(
        format('pid=%s state=%s wait=%s/%s query=%s',
          pid, state, wait_event_type, wait_event, left(query, 100)),
        chr(10)
      )
      INTO v_diag
      FROM pg_stat_activity
      WHERE datname = current_database()
        AND pid <> pg_backend_pid();

      RAISE EXCEPTION 'Barrier timeout (30s). Other sessions:%',
        chr(10) || coalesce(v_diag, 'none');
    END IF;
    PERFORM pg_sleep(0.05);
  END LOOP;

  IF v_order = 'A' THEN
    UPDATE public._batch2a_deadlock_locks SET id = id WHERE id = 2;
  ELSE
    UPDATE public._batch2a_deadlock_locks SET id = id WHERE id = 1;
  END IF;
  RETURN NEW;
END;
$test$;

DROP TRIGGER IF EXISTS trg_test_outbox_real_deadlock ON public.categories;
CREATE TRIGGER trg_test_outbox_real_deadlock
BEFORE INSERT ON public.categories
FOR EACH ROW EXECUTE FUNCTION public.atack_plus_test_outbox_real_deadlock();
SQL

device_json="$("${PSQL[@]}" -X -qAt <<SQL
SELECT set_config('request.jwt.claim.sub', '$auth_user', false) \\g /dev/null
SELECT set_config('request.jwt.claim.role', 'authenticated', false) \\g /dev/null
SELECT public.register_sync_device(
  '$app_user', 'Batch 2A real deadlock regression', 'DESKTOP'
)::text;
SQL
)"
device_id="$(printf '%s' "$device_json" | jq -r '.device_id')"
device_token="$(printf '%s' "$device_json" | jq -r '.device_token')"
if [[ -z "$device_id" || "$device_id" == "null" || -z "$device_token" || "$device_token" == "null" ]]; then
  echo "Could not register the real-deadlock regression device"
  exit 1
fi

run_apply() {
  local order="$1" outbox="$2" output="$3"
  "${PSQL[@]}" -X -qAt >"$output" 2>"$output.err" <<SQL
SELECT set_config('request.jwt.claim.sub', '$auth_user', false) \\g /dev/null
SELECT set_config('request.jwt.claim.role', 'authenticated', false) \\g /dev/null
SELECT set_config('atack_plus.deadlock_order', '$order', false) \\g /dev/null
SET lock_timeout = '0';
SET statement_timeout = '0';
SET ROLE authenticated;
SELECT public.apply_outbox_operation('$outbox', '$device_id', '$device_token');
SQL
}

for iteration in 1 2 3; do
  record_a="$("${PSQL[@]}" -Atc 'SELECT gen_random_uuid()')"
  record_b="$("${PSQL[@]}" -Atc 'SELECT gen_random_uuid()')"
  idem_a="$("${PSQL[@]}" -Atc 'SELECT gen_random_uuid()')"
  idem_b="$("${PSQL[@]}" -Atc 'SELECT gen_random_uuid()')"

  "${PSQL[@]}" >/dev/null <<SQL
SELECT set_config('request.jwt.claim.sub', '$auth_user', false);
SELECT set_config('request.jwt.claim.role', 'authenticated', false);
SET ROLE authenticated;
SELECT public.create_outbox_entry(
  '$store_id', '$device_id', 'categories', 'INSERT', '$record_a', '$idem_a',
  jsonb_build_object('id', '$record_a', 'store_id', '$store_id',
    'name', 'Real deadlock A', 'is_active', true), '$device_token'
);
SELECT public.create_outbox_entry(
  '$store_id', '$device_id', 'categories', 'INSERT', '$record_b', '$idem_b',
  jsonb_build_object('id', '$record_b', 'store_id', '$store_id',
    'name', 'Real deadlock B', 'is_active', true), '$device_token'
);
RESET ROLE;
SQL

  outbox_a="$("${PSQL[@]}" -Atc "SELECT id FROM public.sync_outbox WHERE idempotency_key = '$idem_a'")"
  outbox_b="$("${PSQL[@]}" -Atc "SELECT id FROM public.sync_outbox WHERE idempotency_key = '$idem_b'")"
  if [[ -z "$outbox_a" || -z "$outbox_b" ]]; then
    echo "Could not create Outbox fixtures (iteration $iteration)"
    exit 1
  fi

  run_apply A "$outbox_a" "$tmpdir/a" & pid_a=$!
  run_apply B "$outbox_b" "$tmpdir/b" & pid_b=$!
  set +e
  wait "$pid_a"; status_a=$?
  wait "$pid_b"; status_b=$?
  set -e

  if [[ $status_a -ne 0 || $status_b -ne 0 ]]; then
    echo "A psql session exited unexpectedly (A=$status_a, B=$status_b; iteration $iteration)"
    cat "$tmpdir/a" "$tmpdir/a.err" "$tmpdir/b" "$tmpdir/b.err"
    exit 1
  fi

  # Keep only complete JSON response lines; psql command tags are not JSON.
  json_a="$(grep -E '^\{.*\}$' "$tmpdir/a" | tail -n1 || true)"
  json_b="$(grep -E '^\{.*\}$' "$tmpdir/b" | tail -n1 || true)"
  if [[ -z "$json_a" || -z "$json_b" ]] || ! printf '%s\n%s\n' "$json_a" "$json_b" | jq -s -e '
    length == 2
    and ([.[] | select(.success == true)] | length) == 1
    and ([.[] | select(.success == false and .retryable == true and .error_code == "40P01")] | length) == 1
  ' >/dev/null; then
    echo "Expected one successful Push and one retryable real deadlock victim (iteration $iteration)."
    echo "--- A stdout (escaped) ---"; sed -n 'l' "$tmpdir/a"
    echo "--- A stderr ---"; cat "$tmpdir/a.err"
    echo "--- B stdout (escaped) ---"; sed -n 'l' "$tmpdir/b"
    echo "--- B stderr ---"; cat "$tmpdir/b.err"
    exit 1
  fi
  "${PSQL[@]}" <<SQL
DO \$assert\$
DECLARE
  v_synced integer;
  v_pending integer;
  v_created integer;
BEGIN
  SELECT count(*) INTO v_synced
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'SYNCED';

  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b')
    AND status = 'PENDING' AND retry_count = 0;

  SELECT count(*) INTO v_created
  FROM public.categories
  WHERE id IN ('$record_a', '$record_b');

  IF v_synced <> 1 OR v_pending <> 1 OR v_created <> 1 THEN
    RAISE EXCEPTION
      'Deadlock state mismatch: SYNCED %, PENDING %, created categories %',
      v_synced, v_pending, v_created;
  END IF;
END;
\$assert\$;
SQL

  # Retry the victim on a fresh connection with no deadlock marker.
  victim="$("${PSQL[@]}" -Atc "
    SELECT id FROM public.sync_outbox
    WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'PENDING'
  ")"
  if [[ -z "$victim" ]]; then
    echo "Could not identify the pending deadlock victim (iteration $iteration)"
    exit 1
  fi

  "${PSQL[@]}" -At >/dev/null <<SQL
SELECT set_config('request.jwt.claim.sub', '$auth_user', false);
SELECT set_config('request.jwt.claim.role', 'authenticated', false);
SET ROLE authenticated;
SELECT public.apply_outbox_operation('$victim', '$device_id', '$device_token');
SQL

  "${PSQL[@]}" <<SQL
DO \$final\$
DECLARE
  v_synced integer;
  v_created integer;
  v_pending integer;
BEGIN
  SELECT count(*) INTO v_synced
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b')
    AND status = 'SYNCED' AND retry_count = 0;

  SELECT count(*) INTO v_created
  FROM public.categories
  WHERE id IN ('$record_a', '$record_b');

  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'PENDING';

  IF v_synced <> 2 OR v_created <> 2 OR v_pending <> 0 THEN
    RAISE EXCEPTION
      'Recovery failed: SYNCED %, created categories %, PENDING %',
      v_synced, v_created, v_pending;
  END IF;
END;
\$final\$;
SQL
  echo "PASS: real two-session deadlock + recovery (iteration $iteration)"
done
 "$tmpdir/a" | tail -n1 || true)"
  json_b="$(grep -E '^\\{.*\\}

  "${PSQL[@]}" <<SQL
DO \$assert\$
DECLARE
  v_synced integer;
  v_pending integer;
  v_created integer;
BEGIN
  SELECT count(*) INTO v_synced
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'SYNCED';

  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b')
    AND status = 'PENDING' AND retry_count = 0;

  SELECT count(*) INTO v_created
  FROM public.categories
  WHERE id IN ('$record_a', '$record_b');

  IF v_synced <> 1 OR v_pending <> 1 OR v_created <> 1 THEN
    RAISE EXCEPTION
      'Deadlock state mismatch: SYNCED %, PENDING %, created categories %',
      v_synced, v_pending, v_created;
  END IF;
END;
\$assert\$;
SQL

  # Retry the victim on a fresh connection with no deadlock marker.
  victim="$("${PSQL[@]}" -Atc "
    SELECT id FROM public.sync_outbox
    WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'PENDING'
  ")"
  if [[ -z "$victim" ]]; then
    echo "Could not identify the pending deadlock victim (iteration $iteration)"
    exit 1
  fi

  "${PSQL[@]}" -At >/dev/null <<SQL
SELECT set_config('request.jwt.claim.sub', '$auth_user', false);
SELECT set_config('request.jwt.claim.role', 'authenticated', false);
SET ROLE authenticated;
SELECT public.apply_outbox_operation('$victim', '$device_id', '$device_token');
SQL

  "${PSQL[@]}" <<SQL
DO \$final\$
DECLARE
  v_synced integer;
  v_created integer;
  v_pending integer;
BEGIN
  SELECT count(*) INTO v_synced
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b')
    AND status = 'SYNCED' AND retry_count = 0;

  SELECT count(*) INTO v_created
  FROM public.categories
  WHERE id IN ('$record_a', '$record_b');

  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'PENDING';

  IF v_synced <> 2 OR v_created <> 2 OR v_pending <> 0 THEN
    RAISE EXCEPTION
      'Recovery failed: SYNCED %, created categories %, PENDING %',
      v_synced, v_created, v_pending;
  END IF;
END;
\$final\$;
SQL
  echo "PASS: real two-session deadlock + recovery (iteration $iteration)"
done
 "$tmpdir/b" | tail -n1 || true)"
  if [[ -z "$json_a" || -z "$json_b" ]] || ! printf '%s\n%s\n' "$json_a" "$json_b" | jq -s -e '
    length == 2
    and ([.[] | select(.success == true)] | length) == 1
    and ([.[] | select(.success == false and .retryable == true and .error_code == "40P01")] | length) == 1
  ' >/dev/null; then
    echo "Expected one successful Push and one retryable real deadlock victim (iteration $iteration)."
    echo "--- A stdout (escaped) ---"; sed -n 'l' "$tmpdir/a"
    echo "--- A stderr ---"; cat "$tmpdir/a.err"
    echo "--- B stdout (escaped) ---"; sed -n 'l' "$tmpdir/b"
    echo "--- B stderr ---"; cat "$tmpdir/b.err"
    exit 1
  fi

  "${PSQL[@]}" <<SQL
DO \$assert\$
DECLARE
  v_synced integer;
  v_pending integer;
  v_created integer;
BEGIN
  SELECT count(*) INTO v_synced
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'SYNCED';

  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b')
    AND status = 'PENDING' AND retry_count = 0;

  SELECT count(*) INTO v_created
  FROM public.categories
  WHERE id IN ('$record_a', '$record_b');

  IF v_synced <> 1 OR v_pending <> 1 OR v_created <> 1 THEN
    RAISE EXCEPTION
      'Deadlock state mismatch: SYNCED %, PENDING %, created categories %',
      v_synced, v_pending, v_created;
  END IF;
END;
\$assert\$;
SQL

  # Retry the victim on a fresh connection with no deadlock marker.
  victim="$("${PSQL[@]}" -Atc "
    SELECT id FROM public.sync_outbox
    WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'PENDING'
  ")"
  if [[ -z "$victim" ]]; then
    echo "Could not identify the pending deadlock victim (iteration $iteration)"
    exit 1
  fi

  "${PSQL[@]}" -At >/dev/null <<SQL
SELECT set_config('request.jwt.claim.sub', '$auth_user', false);
SELECT set_config('request.jwt.claim.role', 'authenticated', false);
SET ROLE authenticated;
SELECT public.apply_outbox_operation('$victim', '$device_id', '$device_token');
SQL

  "${PSQL[@]}" <<SQL
DO \$final\$
DECLARE
  v_synced integer;
  v_created integer;
  v_pending integer;
BEGIN
  SELECT count(*) INTO v_synced
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b')
    AND status = 'SYNCED' AND retry_count = 0;

  SELECT count(*) INTO v_created
  FROM public.categories
  WHERE id IN ('$record_a', '$record_b');

  SELECT count(*) INTO v_pending
  FROM public.sync_outbox
  WHERE id IN ('$outbox_a', '$outbox_b') AND status = 'PENDING';

  IF v_synced <> 2 OR v_created <> 2 OR v_pending <> 0 THEN
    RAISE EXCEPTION
      'Recovery failed: SYNCED %, created categories %, PENDING %',
      v_synced, v_created, v_pending;
  END IF;
END;
\$final\$;
SQL
  echo "PASS: real two-session deadlock + recovery (iteration $iteration)"
done
