-- Phase A / C2: conflict data structure, per-table snapshot allowlist and audit actions.
-- Structure only. No detection logic (C3) and no resolution logic (C4).
-- Fail-closed: the preflight runs first and raises before any DDL. One transaction.
-- Replay safe: columns use IF NOT EXISTS, constraints and indexes are guarded.
BEGIN;

SELECT public.assert_phase_a_c2_preconditions();

-- 1. Conflict identity, queue and resolution provenance columns.
ALTER TABLE public.sync_conflicts
  ADD COLUMN IF NOT EXISTS operation_id UUID,
  ADD COLUMN IF NOT EXISTS outbox_id UUID,
  ADD COLUMN IF NOT EXISTS device_id UUID,
  ADD COLUMN IF NOT EXISTS detected_by_user_id UUID,
  ADD COLUMN IF NOT EXISTS conflict_fingerprint TEXT,
  ADD COLUMN IF NOT EXISTS resolution_request_hash TEXT,
  ADD COLUMN IF NOT EXISTS resolution_operation_id UUID,
  ADD COLUMN IF NOT EXISTS cancellation_reason_code TEXT;

-- 2. Deterministic fingerprint. One conflict row per store, operation and snapshot pair.
-- The snapshot pair and the identity fields are immutable once the fingerprint exists.
CREATE OR REPLACE FUNCTION public.set_sync_conflict_fingerprint()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $conflict_fingerprint$
DECLARE
  v_base TEXT;
  v_current TEXT;
  v_expected TEXT;
BEGIN
  IF NEW.local_record_json IS NULL OR NEW.remote_record_json IS NULL THEN
    RETURN NEW;
  END IF;

  v_base := encode(public.atack_digest(
    convert_to(NEW.local_record_json::text, 'UTF8'), 'sha256'), 'hex');
  v_current := encode(public.atack_digest(
    convert_to(NEW.remote_record_json::text, 'UTF8'), 'sha256'), 'hex');

  v_expected := encode(public.atack_digest(convert_to(
    concat_ws('|',
      NEW.store_id::text,
      NEW.table_name,
      NEW.record_uuid::text,
      COALESCE(NEW.operation_id::text, ''),
      v_base,
      v_current
    ), 'UTF8'), 'sha256'), 'hex');

  -- On update, the stored fingerprint must still describe the new row. This
  -- makes the snapshot pair and the identity fields immutable after insert.
  IF TG_OP = 'UPDATE' AND OLD.conflict_fingerprint IS NOT NULL THEN
    IF NEW.conflict_fingerprint IS DISTINCT FROM OLD.conflict_fingerprint THEN
      RAISE EXCEPTION 'conflict_fingerprint is immutable';
    END IF;
    IF v_expected IS DISTINCT FROM OLD.conflict_fingerprint THEN
      RAISE EXCEPTION 'conflict snapshots and identity fields are immutable';
    END IF;
  END IF;

  IF NEW.conflict_fingerprint IS NULL THEN
    NEW.conflict_fingerprint := v_expected;
  ELSIF NEW.conflict_fingerprint IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'conflict_fingerprint does not match its snapshots';
  END IF;

  IF NEW.conflict_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'conflict_fingerprint must be 64 lowercase hex characters';
  END IF;
  RETURN NEW;
END;
$conflict_fingerprint$;

REVOKE ALL ON FUNCTION public.set_sync_conflict_fingerprint()
  FROM PUBLIC, anon, authenticated, service_role;

-- 3. Backfill legacy rows. The formula is the same as the trigger with no operation_id.
UPDATE public.sync_conflicts sc
   SET conflict_fingerprint = encode(public.atack_digest(convert_to(
         concat_ws('|',
           sc.store_id::text,
           sc.table_name,
           sc.record_uuid::text,
           COALESCE(sc.operation_id::text, ''),
           encode(public.atack_digest(convert_to(sc.local_record_json::text, 'UTF8'), 'sha256'), 'hex'),
           encode(public.atack_digest(convert_to(sc.remote_record_json::text, 'UTF8'), 'sha256'), 'hex')
         ), 'UTF8'), 'sha256'), 'hex')
 WHERE sc.conflict_fingerprint IS NULL;

DROP TRIGGER IF EXISTS trg_sync_conflicts_fingerprint ON public.sync_conflicts;
CREATE TRIGGER trg_sync_conflicts_fingerprint
BEFORE INSERT OR UPDATE ON public.sync_conflicts
FOR EACH ROW EXECUTE FUNCTION public.set_sync_conflict_fingerprint();

ALTER TABLE public.sync_conflicts
  ALTER COLUMN conflict_fingerprint SET NOT NULL;

ALTER TABLE public.sync_conflicts
  DROP CONSTRAINT IF EXISTS sync_conflicts_fingerprint_format;
ALTER TABLE public.sync_conflicts
  ADD CONSTRAINT sync_conflicts_fingerprint_format
  CHECK (conflict_fingerprint ~ '^[0-9a-f]{64}$');

-- 4. Reason length: 20-500 for a cancellation, 5-500 otherwise. One constraint, two branches.
ALTER TABLE public.sync_conflicts
  DROP CONSTRAINT IF EXISTS sync_conflicts_reason_length_check;
ALTER TABLE public.sync_conflicts
  ADD CONSTRAINT sync_conflicts_reason_length_check
  CHECK (
    resolution_notes IS NULL
    OR (
      CASE WHEN resolution_status = 'CANCELLED'
           THEN length(btrim(resolution_notes)) BETWEEN 20 AND 500
           ELSE length(btrim(resolution_notes)) BETWEEN 5 AND 500
      END
    )
  );
ALTER TABLE public.sync_conflicts
  DROP CONSTRAINT IF EXISTS sync_conflicts_cancelled_reason_check;
ALTER TABLE public.sync_conflicts
  ADD CONSTRAINT sync_conflicts_cancelled_reason_check
  CHECK (
    resolution_status <> 'CANCELLED'
    OR resolution_notes IS NOT NULL
  );

-- 5. Add QUEUED and CANCELLED. No existing value is removed.
DO $resolution_status$
BEGIN
  IF position('QUEUED' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.sync_conflicts'::regclass
          AND c.conname = 'sync_conflicts_resolution_status_check'
     ))) = 0 THEN
    ALTER TABLE public.sync_conflicts
      DROP CONSTRAINT sync_conflicts_resolution_status_check;
    ALTER TABLE public.sync_conflicts
      ADD CONSTRAINT sync_conflicts_resolution_status_check
      CHECK (resolution_status IN (
        'PENDING','QUEUED','ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE',
        'ACCEPT_DELETE','CANCELLED'
      ));
  END IF;
END
$resolution_status$;

-- 6. Audit actions: keep the six current values, including SETTLE, and add the five conflict events.
DO $audit_actions$
BEGIN
  IF position('CONFLICT_DETECTED' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.audit_logs'::regclass
          AND c.conname = 'audit_logs_action_check'
     ))) = 0 THEN
    ALTER TABLE public.audit_logs
      DROP CONSTRAINT audit_logs_action_check;
    ALTER TABLE public.audit_logs
      ADD CONSTRAINT audit_logs_action_check
      CHECK (action IN (
        'CREATE','UPDATE','DELETE','VOID','SYNC','SETTLE',
        'CONFLICT_DETECTED','CONFLICT_QUEUED','CONFLICT_OPENED',
        'CONFLICT_RESOLVED','CONFLICT_CANCELLED'
      ));
  END IF;
END
$audit_actions$;

-- 7. Same-store support for the new references.
DO $same_store_keys$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.sync_conflicts'::regclass
       AND conname = 'uq_sync_conflicts_id_store'
  ) THEN
    ALTER TABLE public.sync_conflicts
      ADD CONSTRAINT uq_sync_conflicts_id_store UNIQUE (id, store_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.devices'::regclass
       AND conname = 'uq_devices_id_store'
  ) THEN
    ALTER TABLE public.devices
      ADD CONSTRAINT uq_devices_id_store UNIQUE (id, store_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.sync_outbox'::regclass
       AND conname = 'uq_sync_outbox_id_store'
  ) THEN
    ALTER TABLE public.sync_outbox
      ADD CONSTRAINT uq_sync_outbox_id_store UNIQUE (id, store_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.sync_conflicts'::regclass
       AND conname = 'fk_sync_conflicts_device_same_store'
  ) THEN
    ALTER TABLE public.sync_conflicts
      ADD CONSTRAINT fk_sync_conflicts_device_same_store
      FOREIGN KEY (device_id, store_id)
      REFERENCES public.devices(id, store_id) ON DELETE RESTRICT;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.sync_conflicts'::regclass
       AND conname = 'fk_sync_conflicts_outbox_same_store'
  ) THEN
    ALTER TABLE public.sync_conflicts
      ADD CONSTRAINT fk_sync_conflicts_outbox_same_store
      FOREIGN KEY (outbox_id, store_id)
      REFERENCES public.sync_outbox(id, store_id) ON DELETE RESTRICT;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.sync_conflicts'::regclass
       AND conname = 'fk_sync_conflicts_detector_same_store'
  ) THEN
    ALTER TABLE public.sync_conflicts
      ADD CONSTRAINT fk_sync_conflicts_detector_same_store
      FOREIGN KEY (detected_by_user_id, store_id)
      REFERENCES public.users(id, store_id) ON DELETE RESTRICT;
  END IF;
END
$same_store_keys$;

-- 8. One row per operation and snapshot pair; many QUEUED rows with a fixed order.
CREATE UNIQUE INDEX IF NOT EXISTS uq_sync_conflicts_store_fingerprint
  ON public.sync_conflicts(store_id, conflict_fingerprint);

CREATE INDEX IF NOT EXISTS idx_sync_conflicts_queue
  ON public.sync_conflicts(store_id, table_name, record_uuid, created_at, id)
  WHERE resolution_status = 'QUEUED';

-- 9. Append-only conflict event trail.
CREATE TABLE IF NOT EXISTS public.sync_conflict_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL,
  conflict_id UUID NOT NULL,
  event_type TEXT NOT NULL,
  actor_user_id UUID NOT NULL,
  device_id UUID,
  reason_code TEXT,
  reason_text TEXT,
  status_before TEXT,
  status_after TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT sync_conflict_events_event_type_check CHECK (event_type IN (
    'CONFLICT_DETECTED','CONFLICT_QUEUED','CONFLICT_OPENED',
    'CONFLICT_RESOLVED','CONFLICT_CANCELLED'
  )),
  CONSTRAINT sync_conflict_events_status_before_check CHECK (
    status_before IS NULL
    OR status_before IN ('PENDING','QUEUED','ACCEPT_LOCAL','ACCEPT_REMOTE',
                         'MERGE','ACCEPT_DELETE','CANCELLED')
  ),
  CONSTRAINT sync_conflict_events_status_after_check CHECK (
    status_after IS NULL
    OR status_after IN ('PENDING','QUEUED','ACCEPT_LOCAL','ACCEPT_REMOTE',
                        'MERGE','ACCEPT_DELETE','CANCELLED')
  ),
  CONSTRAINT sync_conflict_events_reason_length_check CHECK (
    reason_text IS NULL
    OR (
      CASE WHEN event_type = 'CONFLICT_CANCELLED'
           THEN length(btrim(reason_text)) BETWEEN 20 AND 500
           ELSE length(btrim(reason_text)) BETWEEN 5 AND 500
      END
    )
  ),
  CONSTRAINT sync_conflict_events_cancelled_reason_check CHECK (
    event_type <> 'CONFLICT_CANCELLED'
    OR (reason_text IS NOT NULL AND length(btrim(reason_text)) BETWEEN 20 AND 500)
  ),
  CONSTRAINT fk_sync_conflict_events_conflict_same_store
    FOREIGN KEY (conflict_id, store_id)
    REFERENCES public.sync_conflicts(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_sync_conflict_events_actor_same_store
    FOREIGN KEY (actor_user_id, store_id)
    REFERENCES public.users(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_sync_conflict_events_device_same_store
    FOREIGN KEY (device_id, store_id)
    REFERENCES public.devices(id, store_id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_sync_conflict_events_conflict
  ON public.sync_conflict_events(store_id, conflict_id, created_at, id);

CREATE OR REPLACE FUNCTION public.reject_sync_conflict_event_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $event_immutable$
BEGIN
  RAISE EXCEPTION 'sync_conflict_events is append-only; % is forbidden', TG_OP;
END;
$event_immutable$;

REVOKE ALL ON FUNCTION public.reject_sync_conflict_event_mutation()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS trg_sync_conflict_events_immutable_update_delete
  ON public.sync_conflict_events;
CREATE TRIGGER trg_sync_conflict_events_immutable_update_delete
BEFORE UPDATE OR DELETE ON public.sync_conflict_events
FOR EACH ROW EXECUTE FUNCTION public.reject_sync_conflict_event_mutation();

DROP TRIGGER IF EXISTS trg_sync_conflict_events_immutable_truncate
  ON public.sync_conflict_events;
CREATE TRIGGER trg_sync_conflict_events_immutable_truncate
BEFORE TRUNCATE ON public.sync_conflict_events
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_sync_conflict_event_mutation();

-- 10. Owner-only read through sync.manage. No write grant to authenticated.
ALTER TABLE public.sync_conflict_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sync_conflict_events_manager_select ON public.sync_conflict_events;
CREATE POLICY sync_conflict_events_manager_select ON public.sync_conflict_events
  FOR SELECT TO authenticated
  USING (
    store_id = public.current_user_store_id()
    AND public.has_store_permission(store_id, 'sync.manage')
  );

DROP POLICY IF EXISTS sync_conflict_events_deny_insert ON public.sync_conflict_events;
CREATE POLICY sync_conflict_events_deny_insert ON public.sync_conflict_events
  AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (FALSE);
DROP POLICY IF EXISTS sync_conflict_events_deny_update ON public.sync_conflict_events;
CREATE POLICY sync_conflict_events_deny_update ON public.sync_conflict_events
  AS RESTRICTIVE FOR UPDATE TO authenticated USING (FALSE) WITH CHECK (FALSE);
DROP POLICY IF EXISTS sync_conflict_events_deny_delete ON public.sync_conflict_events;
CREATE POLICY sync_conflict_events_deny_delete ON public.sync_conflict_events
  AS RESTRICTIVE FOR DELETE TO authenticated USING (FALSE);

REVOKE ALL ON TABLE public.sync_conflict_events
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.sync_conflict_events TO authenticated;

-- 11. Snapshot allowlist. The leading rule: only the listed scalar columns.
CREATE OR REPLACE FUNCTION public.sync_conflict_snapshot_allowlist(p_table_name TEXT)
RETURNS TEXT[]
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $allowlist$
BEGIN
  RETURN CASE p_table_name
    WHEN 'products' THEN ARRAY[
      'id','store_id','barcode','name','category_id','brand_id',
      'primary_unit_id','cost_price','default_sale_price','tax_rate',
      'minimum_stock','max_stock','is_active','deleted_at','created_at','updated_at'
    ]
    WHEN 'stock' THEN ARRAY[
      'id','product_id','location_id','quantity','reserved_quantity',
      'available_quantity','last_updated'
    ]
    WHEN 'inventory_batches' THEN ARRAY[
      'id','store_id','product_id','batch_number','quantity','reserved_quantity',
      'available_quantity','expiry_date','cost_per_unit','created_at','updated_at'
    ]
    WHEN 'invoices' THEN ARRAY[
      'id','store_id','invoice_number','type','customer_id','supplier_id',
      'invoice_date','due_date','subtotal','discount_total','tax_total',
      'total_amount','paid_amount','remaining_amount','payment_method','status',
      'deleted_at','created_by','created_at','updated_at'
    ]
    WHEN 'invoice_items' THEN ARRAY[
      'id','invoice_id','product_id','quantity','quantity_unit_id','unit_price',
      'cost_per_unit','discount_percent','discount_amount','tax_rate',
      'tax_amount','line_total','batch_number','expiry_date','created_at'
    ]
    WHEN 'customers' THEN ARRAY[
      'id','store_id','code','name','credit_limit','current_debt',
      'total_sales','is_active','created_at','updated_at'
    ]
    WHEN 'customer_payments' THEN ARRAY[
      'id','customer_id','amount','payment_method','reference_no',
      'created_by','created_at'
    ]
    WHEN 'customer_ledgers' THEN ARRAY[
      'id','customer_id','type','amount','balance','reference_id',
      'created_by','created_at'
    ]
    WHEN 'payment_allocations' THEN ARRAY[
      'id','payment_id','invoice_id','allocated_amount','created_at'
    ]
    WHEN 'suppliers' THEN ARRAY[
      'id','store_id','code','name','current_debt','is_active',
      'created_at','updated_at'
    ]
    WHEN 'supplier_payments' THEN ARRAY[
      'id','supplier_id','amount','payment_method','reference_no',
      'created_by','created_at'
    ]
    WHEN 'supplier_ledger' THEN ARRAY[
      'id','supplier_id','type','amount','balance','reference_id',
      'created_by','created_at'
    ]
    WHEN 'product_seller_discount_limits' THEN ARRAY[
      'id','store_id','product_id','max_discount_percent','updated_by','updated_at'
    ]
    WHEN 'sale_price_audit_snapshots' THEN ARRAY[
      'id','store_id','invoice_id','invoice_item_id','product_id','seller_user_id',
      'event_type','quantity','unit_id','list_unit_price','actual_unit_price',
      'line_discount_amount','effective_unit_price','discount_percent','recorded_at'
    ]
    ELSE NULL
  END;
END;
$allowlist$;

CREATE OR REPLACE FUNCTION public.sanitize_sync_conflict_snapshot(
  p_table_name TEXT,
  p_record JSONB
) RETURNS JSONB
LANGUAGE plpgsql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $sanitize$
DECLARE
  v_allowed TEXT[];
  v_out JSONB := '{}'::jsonb;
  v_key TEXT;
  v_value JSONB;
  v_text TEXT;
BEGIN
  IF p_record IS NULL OR jsonb_typeof(p_record) <> 'object' THEN
    RAISE EXCEPTION 'Conflict snapshot must be a JSON object';
  END IF;

  v_allowed := public.sync_conflict_snapshot_allowlist(p_table_name);
  IF v_allowed IS NULL THEN
    RAISE EXCEPTION 'Table % is not an approved conflict snapshot target', p_table_name;
  END IF;

  FOR v_key, v_value IN
    SELECT e.key, e.value FROM jsonb_each(p_record) AS e
  LOOP
    CONTINUE WHEN NOT (v_key = ANY (v_allowed));
    CONTINUE WHEN jsonb_typeof(v_value) IN ('object', 'array');

    IF jsonb_typeof(v_value) = 'string' THEN
      v_text := v_value #>> '{}';
      IF length(v_text) > 500 THEN
        v_value := to_jsonb(left(v_text, 500));
      END IF;
    END IF;

    v_out := v_out || jsonb_build_object(v_key, v_value);
  END LOOP;

  IF p_record ? 'id' AND NOT (v_out ? 'id') THEN
    RAISE EXCEPTION 'Conflict snapshot must keep the record id';
  END IF;
  IF p_record ? 'store_id' AND NOT (v_out ? 'store_id') THEN
    RAISE EXCEPTION 'Conflict snapshot must keep the store_id';
  END IF;

  RETURN v_out;
END;
$sanitize$;

REVOKE ALL ON FUNCTION public.sync_conflict_snapshot_allowlist(TEXT)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.sanitize_sync_conflict_snapshot(TEXT, JSONB)
  FROM PUBLIC, anon, authenticated, service_role;

-- 12. Second guard: forbidden targets and credential-like snapshot keys never enter a conflict row.
CREATE OR REPLACE FUNCTION public.guard_sync_conflict_snapshot_keys()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $snapshot_guard$
DECLARE
  v_key TEXT;
BEGIN
  IF NEW.table_name IN (
       'users','devices','device_credentials','stores','audit_logs',
       'sync_conflicts','sync_conflict_events'
     ) THEN
    RAISE EXCEPTION 'Table % cannot be a conflict target', NEW.table_name;
  END IF;

  IF NEW.local_record_json IS NULL OR jsonb_typeof(NEW.local_record_json) <> 'object'
     OR NEW.remote_record_json IS NULL OR jsonb_typeof(NEW.remote_record_json) <> 'object' THEN
    RETURN NEW;
  END IF;

  SELECT k INTO v_key
    FROM (
      SELECT jsonb_object_keys(NEW.local_record_json) AS k
      UNION
      SELECT jsonb_object_keys(NEW.remote_record_json)
    ) AS keys
   WHERE lower(k) LIKE '%password%'
      OR lower(k) LIKE '%secret%'
      OR lower(k) LIKE '%token%'
      OR lower(k) LIKE '%hash%'
      OR lower(k) LIKE '%credential%'
      OR lower(k) LIKE '%api_key%'
      OR lower(k) LIKE '%jwt%'
      OR lower(k) LIKE '%session%'
   LIMIT 1;

  IF v_key IS NOT NULL THEN
    RAISE EXCEPTION 'Conflict snapshot key % is forbidden', v_key;
  END IF;

  RETURN NEW;
END;
$snapshot_guard$;

REVOKE ALL ON FUNCTION public.guard_sync_conflict_snapshot_keys()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS trg_sync_conflicts_snapshot_guard ON public.sync_conflicts;
CREATE TRIGGER trg_sync_conflicts_snapshot_guard
BEFORE INSERT OR UPDATE ON public.sync_conflicts
FOR EACH ROW EXECUTE FUNCTION public.guard_sync_conflict_snapshot_keys();

-- 13. Postconditions. The transaction fails if the structure is not the expected one.
DO $c2_postconditions$
DECLARE
  v_missing TEXT;
BEGIN
  SELECT string_agg(c.name, ', ') INTO v_missing
    FROM (
      VALUES
        ('operation_id'),('outbox_id'),('device_id'),('detected_by_user_id'),
        ('conflict_fingerprint'),('resolution_request_hash'),
        ('resolution_operation_id'),('cancellation_reason_code')
    ) AS c(name)
   WHERE NOT EXISTS (
     SELECT 1 FROM information_schema.columns col
      WHERE col.table_schema = 'public'
        AND col.table_name = 'sync_conflicts'
        AND col.column_name = c.name
   );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'C2 postcondition failed: missing sync_conflicts columns: %', v_missing;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns col
     WHERE col.table_schema = 'public'
       AND col.table_name = 'sync_conflicts'
       AND col.column_name = 'conflict_fingerprint'
       AND col.is_nullable = 'NO'
  ) THEN
    RAISE EXCEPTION 'C2 postcondition failed: conflict_fingerprint is still nullable';
  END IF;

  IF position('CANCELLED' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.sync_conflicts'::regclass
          AND c.conname = 'sync_conflicts_resolution_status_check'
     ))) = 0 THEN
    RAISE EXCEPTION 'C2 postcondition failed: CANCELLED is missing from resolution_status';
  END IF;

  IF position('CONFLICT_CANCELLED' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.audit_logs'::regclass
          AND c.conname = 'audit_logs_action_check'
     ))) = 0
     OR position('SETTLE' IN pg_get_constraintdef((
       SELECT c.oid FROM pg_constraint c
        WHERE c.conrelid = 'public.audit_logs'::regclass
          AND c.conname = 'audit_logs_action_check'
     ))) = 0 THEN
    RAISE EXCEPTION 'C2 postcondition failed: audit_logs_action_check is incomplete';
  END IF;

  IF to_regclass('public.uq_sync_conflicts_one_pending_target') IS NULL THEN
    RAISE EXCEPTION 'C2 postcondition failed: the single-PENDING index was lost';
  END IF;

  IF to_regclass('public.uq_sync_conflicts_store_fingerprint') IS NULL
     OR to_regclass('public.idx_sync_conflicts_queue') IS NULL
     OR to_regclass('public.idx_sync_conflict_events_conflict') IS NULL THEN
    RAISE EXCEPTION 'C2 postcondition failed: a C2 index is missing';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_class c
                  WHERE c.oid = 'public.sync_conflict_events'::regclass
                    AND c.relrowsecurity) THEN
    RAISE EXCEPTION 'C2 postcondition failed: RLS is not enabled on sync_conflict_events';
  END IF;

  IF has_table_privilege('authenticated','public.sync_conflict_events','INSERT')
     OR has_table_privilege('authenticated','public.sync_conflict_events','UPDATE')
     OR has_table_privilege('authenticated','public.sync_conflict_events','DELETE') THEN
    RAISE EXCEPTION 'C2 postcondition failed: authenticated has write access to conflict events';
  END IF;
END
$c2_postconditions$;

COMMIT;
