#!/usr/bin/env bash
set -euo pipefail

: "${PGPASSWORD:?PGPASSWORD is required}"

PSQL=(psql -X -h "${PGHOST:-localhost}" -U "${PGUSER:-postgres}" -d "${PGDATABASE:-atack_plus_test}" -v ON_ERROR_STOP=1)
STORE="10000000-0000-4000-8000-000000000001"
OWNER_AUTH="20000000-0000-4000-8000-000000000001"
OWNER_USER="30000000-0000-4000-8000-000000000001"
RECORD="96400000-0000-4000-8000-000000000001"
CONFLICT="96500000-0000-4000-8000-000000000001"
FIRST_LOG="$(mktemp)"
SECOND_LOG="$(mktemp)"

cleanup() {
  "${PSQL[@]}" >/dev/null <<SQL || true
DELETE FROM public.categories WHERE id='${RECORD}'::uuid AND store_id='${STORE}'::uuid;
DELETE FROM public.change_log WHERE store_id='${STORE}'::uuid AND record_uuid='${RECORD}'::uuid;
DELETE FROM public.sync_conflicts WHERE id='${CONFLICT}'::uuid;
-- audit_logs is intentionally append-only; its single CI fixture event remains
-- in the disposable database and is removed when the workflow database exits.
SQL
  rm -f "${FIRST_LOG}" "${SECOND_LOG}"
}
trap cleanup EXIT

"${PSQL[@]}" >/dev/null <<SQL
INSERT INTO public.categories(id,store_id,name)
VALUES ('${RECORD}'::uuid,'${STORE}'::uuid,'Stage6 concurrent before');
INSERT INTO public.sync_conflicts(
  id,store_id,table_name,record_uuid,conflict_type,local_record_json,remote_record_json
) VALUES (
  '${CONFLICT}'::uuid,'${STORE}'::uuid,'categories','${RECORD}'::uuid,'DUPLICATE',
  jsonb_build_object('id','${RECORD}'::uuid,'store_id','${STORE}'::uuid,'name','Stage6 concurrent local'),
  jsonb_build_object('id','${RECORD}'::uuid,'store_id','${STORE}'::uuid,'name','Stage6 concurrent remote')
);
SQL

run_resolution() {
  "${PSQL[@]}" -qAt <<SQL
BEGIN;
SELECT set_config('request.jwt.claim.sub','${OWNER_AUTH}',TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
SET LOCAL ROLE authenticated;
SELECT public.resolve_sync_conflict(
  '${CONFLICT}'::uuid,
  'ACCEPT_REMOTE',
  '${OWNER_USER}'::uuid,
  'Concurrent identical owner decision',
  NULL
);
SELECT pg_sleep(2);
COMMIT;
SQL
}

# Session one obtains the conflict-row lock and deliberately holds its
# transaction open after resolving. Session two must wait, then return the
# same successful decision as an idempotent duplicate without a second audit.
run_resolution >"${FIRST_LOG}" 2>&1 &
FIRST_PID=$!
# Wait until session one has returned from the resolver but is still holding
# its transaction open in pg_sleep; this removes scheduler-order ambiguity.
for _ in {1..100}; do
  if grep -q '"success": true' "${FIRST_LOG}"; then break; fi
  sleep 0.05
done
grep -q '"success": true' "${FIRST_LOG}" || {
  echo "First concurrent resolver did not acquire and apply the conflict in time" >&2
  cat "${FIRST_LOG}" >&2
  exit 1
}
run_resolution >"${SECOND_LOG}" 2>&1 &
SECOND_PID=$!

wait "${FIRST_PID}"
wait "${SECOND_PID}"

grep -q '"success": true' "${FIRST_LOG}" || {
  echo "First concurrent conflict decision failed:" >&2; cat "${FIRST_LOG}" >&2; exit 1;
}
grep -q '"duplicate": false' "${FIRST_LOG}" || {
  echo "First concurrent decision was not the original application:" >&2; cat "${FIRST_LOG}" >&2; exit 1;
}
grep -q '"success": true' "${SECOND_LOG}" || {
  echo "Second concurrent conflict decision failed:" >&2; cat "${SECOND_LOG}" >&2; exit 1;
}
grep -q '"duplicate": true' "${SECOND_LOG}" || {
  echo "Second concurrent decision did not return an idempotent replay:" >&2; cat "${SECOND_LOG}" >&2; exit 1;
}

"${PSQL[@]}" >/dev/null <<SQL
DO \$assert_concurrent_resolution\$
BEGIN
  IF (SELECT count(*) FROM public.audit_logs
       WHERE entity_type='sync_conflicts'
         AND entity_id='${CONFLICT}'::uuid
         AND action='SYNC') <> 1 THEN
    RAISE EXCEPTION 'Concurrent resolution produced more than one decision audit event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE id='${CONFLICT}'::uuid
       AND resolution_status='ACCEPT_REMOTE'
       AND resolution_request_hash IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Concurrent resolution did not persist the final decision';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.categories
     WHERE id='${RECORD}'::uuid
       AND name='Stage6 concurrent remote'
  ) THEN
    RAISE EXCEPTION 'Concurrent resolution did not persist the selected metadata';
  END IF;
END
\$assert_concurrent_resolution\$;
SQL

echo "PASS: concurrent identical conflict decisions serialize; one applies and the retry is idempotent with one audit event"
