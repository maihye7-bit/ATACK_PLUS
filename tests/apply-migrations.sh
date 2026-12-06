#!/usr/bin/env bash
set -euo pipefail

: "${DB_URL:?DB_URL is required}"

MIGRATIONS_DIR="supabase/migrations"
WAREHOUSE_MIGRATION="20261202160800_store_scoped_warehouses.sql"
FK_HISTORY_MIGRATION="20261202163900_fk_history_restrict.sql"

shopt -s nullglob
migrations=("$MIGRATIONS_DIR"/*.sql)
if [[ ${#migrations[@]} -eq 0 ]]; then
  echo "No canonical Supabase migrations found in $MIGRATIONS_DIR" >&2
  exit 1
fi

declare -A migration_versions=()
for migration in "${migrations[@]}"; do
  version="$(basename "$migration" | cut -d_ -f1)"
  if [[ ! "$version" =~ ^[0-9]{14}$ ]]; then
    echo "Migration filename has an invalid version: $migration" >&2
    exit 1
  fi
  if [[ -n "${migration_versions[$version]:-}" ]]; then
    echo "Duplicate migration version $version: ${migration_versions[$version]} and $migration" >&2
    exit 1
  fi
  migration_versions["$version"]="$migration"
done

warehouse_fixture_applied=false
fk_preflight_applied=false
for migration in "${migrations[@]}"; do
  if [[ "$(basename "$migration")" == "$WAREHOUSE_MIGRATION" ]]; then
    echo "Seeding legacy warehouse rows before $migration"
    psql "$DB_URL" -v ON_ERROR_STOP=1 -f tests/phase3-warehouse-legacy-fixture.sql
    warehouse_fixture_applied=true
  fi
  if [[ "$(basename "$migration")" == "$FK_HISTORY_MIGRATION" ]]; then
    echo "Running read-only FK catalog preflight before $migration"
    psql "$DB_URL" -v ON_ERROR_STOP=1 -f tests/phase2-fk-catalog-preflight.sql
    fk_preflight_applied=true
  fi
  echo "Applying $migration"
  psql "$DB_URL" -v ON_ERROR_STOP=1 -f "$migration"
done

if [[ "$warehouse_fixture_applied" != true || "$fk_preflight_applied" != true ]]; then
  echo "A required migration-order regression hook did not run" >&2
  exit 1
fi

psql "$DB_URL" -v ON_ERROR_STOP=1 -f tests/manual-owner-only-regression.sql
