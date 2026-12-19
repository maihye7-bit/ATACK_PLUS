#!/usr/bin/env bash
# Phase A / C4.2 Phase 1 migration replay test.
# Creates an isolated temporary database, applies the full migration chain, then
# re-applies the four Phase 1 C4.2 migrations to prove guarded/idempotent DDL,
# and runs the Phase 1 SQL regressions on the result. Drops the temporary DB.
#
# Requirements: PostgreSQL 16 with pgcrypto, psql in PATH, PGPASSWORD.
# Environment: PGHOST, PGPORT, PGUSER, PGPASSWORD, PGDATABASE (base name).
set -euo pipefail

: "${PGPASSWORD:?PGPASSWORD is required}"
PGHOST="${PGHOST:-localhost}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGDATABASE="${PGDATABASE:-atack_plus_test}"
REPLAY_DB="${PGDATABASE}_c42_replay_$$"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PSQL=(psql -X -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -v ON_ERROR_STOP=1)

cleanup() {
  "${PSQL[@]}" -d postgres -q -c "DROP DATABASE IF EXISTS \"${REPLAY_DB}\" WITH (FORCE);" >/dev/null 2>&1 || true
}
trap cleanup EXIT

"${PSQL[@]}" -d postgres -q -c "DROP DATABASE IF EXISTS \"${REPLAY_DB}\" WITH (FORCE);"
"${PSQL[@]}" -d postgres -q -c "CREATE DATABASE \"${REPLAY_DB}\";"

"${PSQL[@]}" -d "$REPLAY_DB" -q <<'SQL'
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END $$;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID LANGUAGE sql STABLE AS $$
  SELECT NULLIF(btrim(COALESCE(current_setting('request.jwt.claim.sub', true), current_setting('request.jwt.sub', true), '')), '')::uuid
$$;
CREATE OR REPLACE FUNCTION auth.role() RETURNS TEXT LANGUAGE sql STABLE AS $$
  SELECT COALESCE(NULLIF(btrim(current_setting('request.jwt.claim.role', true)), ''),
                  NULLIF(btrim(current_setting('request.jwt.role', true)), ''), 'authenticated')
$$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.role() TO anon, authenticated, service_role;
CREATE TABLE IF NOT EXISTS auth.users (
  id UUID PRIMARY KEY, email TEXT, phone TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
GRANT SELECT ON auth.users TO service_role, authenticated;
SQL

for f in "${ROOT}"/supabase/migrations/*.sql; do
  "${PSQL[@]}" -d "$REPLAY_DB" -q -f "$f" >/dev/null
done
echo "PASS: full migration chain applied on a fresh database"

# Seed one store before re-applying so replay side effects can be checked.
"${PSQL[@]}" -d "$REPLAY_DB" -qAt -c "
  INSERT INTO public.stores(id,name)
  VALUES ('c4600000-0000-4000-8000-000000000001','C4.2 Replay Store');
  INSERT INTO public.users(id,auth_user_id,store_id,username,full_name,is_active)
  VALUES ('c4600000-0000-4000-8000-000000000011','c4600000-0000-4000-8000-000000000091',
          'c4600000-0000-4000-8000-000000000001','replay_owner','Replay Owner',TRUE);
  INSERT INTO public.user_roles(user_id,role_id)
  VALUES ('c4600000-0000-4000-8000-000000000011','owner');
" >/dev/null

for f in \
  "${ROOT}/supabase/migrations/20261218090000_phase_a_c4_2_preflight.sql" \
  "${ROOT}/supabase/migrations/20261218100000_phase_a_c4_2_lifecycle_schema.sql" \
  "${ROOT}/supabase/migrations/20261218100100_phase_a_c4_2_invoice_lifecycle_rpcs.sql" \
  "${ROOT}/supabase/migrations/20261218100200_phase_a_c4_2_sale_payment_return_integration.sql"; do
  "${PSQL[@]}" -d "$REPLAY_DB" -q -f "$f" >/dev/null
done
echo "PASS: Phase 1 C4.2 migrations re-applied without error"

cnt="$("${PSQL[@]}" -d "$REPLAY_DB" -qAt -c "
  SELECT
    (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='invoices' AND column_name IN ('billing_version','settlement_version'))::TEXT || ',' ||
    (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='stock_movements' AND column_name IN ('invoice_item_id','correction_id','reversal_of_movement_id'))::TEXT || ',' ||
    (SELECT count(*) FROM public.chart_of_accounts WHERE store_id='c4600000-0000-4000-8000-000000000001' AND account_code='2120')::TEXT || ',' ||
    (SELECT count(*) FROM public.chart_of_accounts WHERE store_id='c4600000-0000-4000-8000-000000000001' AND account_code='2120' AND is_active)::TEXT || ',' ||
    (SELECT count(*) FROM public.chart_of_accounts WHERE store_id='c4600000-0000-4000-8000-000000000001')::TEXT || ',' ||
    (SELECT count(*) FROM public.invoice_refund_obligations WHERE store_id='c4600000-0000-4000-8000-000000000001')::TEXT || ',' ||
    (SELECT count(*) FROM pg_trigger WHERE tgname='trg_payment_allocations_bump_settlement')::TEXT;")"
if [[ "$cnt" != "2,3,1,1,20,0,0" ]]; then
  echo "FAIL: unexpected object counts after replay: $cnt"
  exit 1
fi
echo "PASS: object counts after replay = $cnt (columns, links, 2120, active 2120, accounts, obligations, legacy GUC trigger)"

"${PSQL[@]}" -d "$REPLAY_DB" -q -f "${ROOT}/tests/phase-a-c4-2-lifecycle-regression.sql" >/dev/null
"${PSQL[@]}" -d "$REPLAY_DB" -q -f "${ROOT}/tests/phase-a-c4-2-integration-regression.sql" >/dev/null
PGDATABASE="$REPLAY_DB" PGHOST="$PGHOST" PGPORT="$PGPORT" PGUSER="$PGUSER" \
  bash "${ROOT}/tests/phase-a-c4-2-two-session-concurrency.sh" >/dev/null
echo "PASS: Phase 1 regressions pass on the replayed database"
echo "C4.2 Phase 1 migration replay passed"
