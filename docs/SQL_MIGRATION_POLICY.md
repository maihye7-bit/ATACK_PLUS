# Database migration source of truth

`supabase/migrations/` is the canonical, ordered schema history for fresh local
and hosted Supabase databases. Migration filenames use chronological timestamps;
new schema changes must be added as new migrations and must not rewrite a
migration that has already been applied to a shared database.

The existing SQL files in `docs/` are retained as historical working copies and
for reference. CI and fresh-database setup must apply the canonical migrations,
not replay those documentation files independently. `tests/apply-migrations.sh`
is the PostgreSQL-only CI adapter; the Supabase Auth workflow uses
`supabase db reset` to exercise the native migration chain.

The manual first-owner SQL is an operational procedure, not a schema migration.
Create the Auth identity in the Supabase Dashboard, then use
`docs/OWNER_ACCOUNT_MANUAL_PROVISIONING.sql` only after a separate approval for
that hosted database write. The authenticated first-store RPC and the old
`owner-bootstrap` prototype are not part of the supported provisioning path.

These changes do not authorize running migrations against a hosted project.
