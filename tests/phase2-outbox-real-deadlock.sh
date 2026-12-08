#!/usr/bin/env bash
set -euo pipefail
: "${PGPASSWORD:?PGPASSWORD must be set}"
PSQL=(psql -h localhost -U postgres -d atack_plus_test -v ON_ERROR_STOP=1)
store_id="10000000-0000-4000-8000-000000000001"
auth_user="20000000-0000-4000-8000-000000000001"
app_user="30000000-0000-4000-8000-000000000001"
lock_a="97000000-0000-4000-8000-000000000101"
lock_b="97000000-0000-4000-8000-000000000102"
record_a="97000000-0000-4000-8000-000000000111"
record_b="97000000-0000-4000-8000-000000000112"
idem_a="98000000-0000-4000-8000-000000000111"
idem_b="98000000-0000-4000-8000-000000000112"
tmpdir="$(mktemp -d)"
cleanup() {
  "${PSQL[@]}" >/dev/null 2>&1 <<'SQL' || true
DROP TRIGGER IF EXISTS trg_test_outbox_real_deadlock ON public.categories;
DROP FUNCTION IF EXISTS public.atack_plus_test_outbox_real_deadlock();
SQL
  rm -rf "$tmpdir"
}
trap cleanup EXIT

"${PSQL[@]}" <<SQL
INSERT INTO public.categories(id,store_id,name,is_active)
VALUES ('$lock_a','$store_id','Outbox deadlock lock A',TRUE),
       ('$lock_b','$store_id','Outbox deadlock lock B',TRUE)
ON CONFLICT (id) DO NOTHING;
CREATE OR REPLACE FUNCTION public.atack_plus_test_outbox_real_deadlock()
RETURNS trigger LANGUAGE plpgsql AS \$test\$
DECLARE
  v_order TEXT := current_setting('atack_plus.deadlock_order', TRUE);
  v_arrived INTEGER;
  v_wait INTEGER := 0;
BEGIN
  IF v_order = 'A' THEN
    UPDATE public.categories SET name=name WHERE id='$lock_a';
  ELSIF v_order = 'B' THEN
    UPDATE public.categories SET name=name WHERE id='$lock_b';
  ELSE
    RAISE EXCEPTION 'Missing deadlock order marker';
  END IF;

  -- Both transactions must hold their first, opposite row lock before either
  -- attempts the second. Shared transaction advisory locks form a real barrier.
  PERFORM pg_advisory_xact_lock_shared(987654321::bigint);
  LOOP
    SELECT count(*) INTO v_arrived
    FROM pg_locks
    WHERE locktype='advisory'
      AND classid=0
      AND objid=987654321
      AND objsubid=1
      AND mode='ShareLock'
      AND granted;
    EXIT WHEN v_arrived >= 2;
    v_wait := v_wait + 1;
    IF v_wait >= 200 THEN
      RAISE EXCEPTION 'Timed out waiting for both deadlock sessions at barrier';
    END IF;
    PERFORM pg_sleep(0.05);
  END LOOP;

  IF v_order = 'A' THEN
    UPDATE public.categories SET name=name WHERE id='$lock_b';
  ELSE
    UPDATE public.categories SET name=name WHERE id='$lock_a';
  END IF;
  RETURN NEW;
END;
\$test\$;
DROP TRIGGER IF EXISTS trg_test_outbox_real_deadlock ON public.categories;
CREATE TRIGGER trg_test_outbox_real_deadlock BEFORE INSERT ON public.categories
FOR EACH ROW EXECUTE FUNCTION public.atack_plus_test_outbox_real_deadlock();
SQL

device_json="$("${PSQL[@]}" -At <<SQL
SELECT set_config('request.jwt.claim.sub','$auth_user',false);
SELECT set_config('request.jwt.claim.role','authenticated',false);
SELECT public.register_sync_device('$app_user','Batch 2A real deadlock regression','DESKTOP');
SQL
)"
device_json="$(printf '%s\n' "$device_json" | tail -n1)"
device_id="$(printf '%s' "$device_json" | jq -r '.device_id')"
device_token="$(printf '%s' "$device_json" | jq -r '.device_token')"
if [[ -z "$device_id" || "$device_id" == "null" || -z "$device_token" || "$device_token" == "null" ]]; then
  echo "Could not register the real-deadlock regression device"; exit 1
fi

"${PSQL[@]}" >/dev/null <<SQL
SELECT set_config('request.jwt.claim.sub','$auth_user',false);
SELECT set_config('request.jwt.claim.role','authenticated',false);
SET ROLE authenticated;
SELECT public.create_outbox_entry('$store_id','$device_id','categories','INSERT','$record_a','$idem_a',
 jsonb_build_object('id','$record_a','store_id','$store_id','name','Real deadlock operation A','is_active',TRUE),'$device_token');
SELECT public.create_outbox_entry('$store_id','$device_id','categories','INSERT','$record_b','$idem_b',
 jsonb_build_object('id','$record_b','store_id','$store_id','name','Real deadlock operation B','is_active',TRUE),'$device_token');
RESET ROLE;
SQL
outbox_a="$("${PSQL[@]}" -Atc "SELECT id FROM public.sync_outbox WHERE idempotency_key='$idem_a'")"
outbox_b="$("${PSQL[@]}" -Atc "SELECT id FROM public.sync_outbox WHERE idempotency_key='$idem_b'")"
if [[ -z "$outbox_a" || -z "$outbox_b" ]]; then echo "Could not create Outbox fixtures"; exit 1; fi

run_apply() {
  local order="$1" outbox="$2" output="$3"
  "${PSQL[@]}" -At >"$output" 2>"$output.err" <<SQL
SELECT set_config('request.jwt.claim.sub','$auth_user',false);
SELECT set_config('request.jwt.claim.role','authenticated',false);
SELECT set_config('atack_plus.deadlock_order','$order',false);
SET ROLE authenticated;
SELECT public.apply_outbox_operation('$outbox','$device_id','$device_token');
SQL
}
run_apply A "$outbox_a" "$tmpdir/a" & pid_a=$!
run_apply B "$outbox_b" "$tmpdir/b" & pid_b=$!
wait "$pid_a"; wait "$pid_b"

printf '%s\n%s\n' "$(tail -n1 "$tmpdir/a")" "$(tail -n1 "$tmpdir/b")" | jq -s -e '
 length == 2 and ([.[] | select(.success == true)] | length) == 1 and
 ([.[] | select(.success == false and .retryable == true and .error_code == "40P01")] | length) == 1
' >/dev/null || {
 echo "Expected one successful Push and one retryable real deadlock victim."
 cat "$tmpdir/a" "$tmpdir/a.err" "$tmpdir/b" "$tmpdir/b.err"; exit 1;
}
"${PSQL[@]}" <<SQL
DO \$assert\$
DECLARE v_synced INTEGER; v_pending INTEGER;
BEGIN
 SELECT count(*) INTO v_synced FROM public.sync_outbox WHERE id IN ('$outbox_a','$outbox_b') AND status='SYNCED';
 SELECT count(*) INTO v_pending FROM public.sync_outbox WHERE id IN ('$outbox_a','$outbox_b') AND status='PENDING' AND retry_count=0;
 IF v_synced<>1 OR v_pending<>1 THEN RAISE EXCEPTION 'Real deadlock state mismatch: SYNCED %, PENDING %',v_synced,v_pending; END IF;
 RAISE NOTICE 'PASS: two-session PostgreSQL deadlock; victim remains PENDING/retryable and peer commits';
END;
\$assert\$;
SQL
