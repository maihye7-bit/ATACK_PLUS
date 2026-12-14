-- Phase A / C2: fail-closed preflight for the conflict structure migration.
-- Read-only with respect to data: it inspects the catalog and the existing rows.
-- This file creates only this function. It is the one DDL object that exists
-- before the preflight runs: the structure migration calls the function before
-- its first structural DDL statement.
-- If any check fails, the structure migration stops and its transaction changes nothing.

BEGIN;

CREATE OR REPLACE FUNCTION public.assert_phase_a_c2_preconditions()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $c2_preflight$
DECLARE
  c_required_tables CONSTANT TEXT[] := ARRAY[
    'stores','users','devices','sync_outbox','sync_conflicts','audit_logs',
    'products','stock','inventory_batches','invoices','invoice_items',
    'customers','customer_ledgers','customer_payments','payment_allocations',
    'suppliers','supplier_ledger','supplier_payments',
    'product_seller_discount_limits','sale_price_audit_snapshots'
  ];
  c_allowed_columns CONSTANT TEXT[] := ARRAY[
    'products.id','products.store_id','products.barcode','products.name',
    'products.category_id','products.brand_id','products.primary_unit_id',
    'products.cost_price','products.default_sale_price','products.tax_rate',
    'products.minimum_stock','products.max_stock','products.is_active',
    'products.deleted_at','products.created_at','products.updated_at',
    'stock.id','stock.product_id','stock.location_id','stock.quantity',
    'stock.reserved_quantity','stock.available_quantity','stock.last_updated',
    'inventory_batches.id','inventory_batches.store_id','inventory_batches.product_id',
    'inventory_batches.batch_number','inventory_batches.quantity',
    'inventory_batches.reserved_quantity','inventory_batches.available_quantity',
    'inventory_batches.expiry_date','inventory_batches.cost_per_unit',
    'inventory_batches.created_at','inventory_batches.updated_at',
    'invoices.id','invoices.store_id','invoices.invoice_number','invoices.type',
    'invoices.customer_id','invoices.supplier_id','invoices.invoice_date',
    'invoices.due_date','invoices.subtotal','invoices.discount_total',
    'invoices.tax_total','invoices.total_amount','invoices.paid_amount',
    'invoices.remaining_amount','invoices.payment_method','invoices.status',
    'invoices.deleted_at','invoices.created_by','invoices.created_at',
    'invoices.updated_at',
    'invoice_items.id','invoice_items.invoice_id','invoice_items.product_id',
    'invoice_items.quantity','invoice_items.quantity_unit_id',
    'invoice_items.unit_price','invoice_items.cost_per_unit',
    'invoice_items.discount_percent','invoice_items.discount_amount',
    'invoice_items.tax_rate','invoice_items.tax_amount','invoice_items.line_total',
    'invoice_items.batch_number','invoice_items.expiry_date','invoice_items.created_at',
    'customers.id','customers.store_id','customers.code','customers.name',
    'customers.credit_limit','customers.current_debt','customers.total_sales',
    'customers.is_active','customers.created_at','customers.updated_at',
    'customer_payments.id','customer_payments.customer_id','customer_payments.amount',
    'customer_payments.payment_method','customer_payments.reference_no',
    'customer_payments.created_by','customer_payments.created_at',
    'customer_ledgers.id','customer_ledgers.customer_id','customer_ledgers.type',
    'customer_ledgers.amount','customer_ledgers.balance','customer_ledgers.reference_id',
    'customer_ledgers.created_by','customer_ledgers.created_at',
    'payment_allocations.id','payment_allocations.payment_id',
    'payment_allocations.invoice_id','payment_allocations.allocated_amount',
    'payment_allocations.created_at',
    'suppliers.id','suppliers.store_id','suppliers.code','suppliers.name',
    'suppliers.current_debt','suppliers.is_active','suppliers.created_at',
    'suppliers.updated_at',
    'supplier_payments.id','supplier_payments.supplier_id','supplier_payments.amount',
    'supplier_payments.payment_method','supplier_payments.reference_no',
    'supplier_payments.created_by','supplier_payments.created_at',
    'supplier_ledger.id','supplier_ledger.supplier_id','supplier_ledger.type',
    'supplier_ledger.amount','supplier_ledger.balance','supplier_ledger.reference_id',
    'supplier_ledger.created_by','supplier_ledger.created_at',
    'product_seller_discount_limits.id','product_seller_discount_limits.store_id',
    'product_seller_discount_limits.product_id',
    'product_seller_discount_limits.max_discount_percent',
    'product_seller_discount_limits.updated_by',
    'product_seller_discount_limits.updated_at',
    'sale_price_audit_snapshots.id','sale_price_audit_snapshots.store_id',
    'sale_price_audit_snapshots.invoice_id','sale_price_audit_snapshots.invoice_item_id',
    'sale_price_audit_snapshots.product_id','sale_price_audit_snapshots.seller_user_id',
    'sale_price_audit_snapshots.event_type','sale_price_audit_snapshots.quantity',
    'sale_price_audit_snapshots.unit_id','sale_price_audit_snapshots.list_unit_price',
    'sale_price_audit_snapshots.actual_unit_price',
    'sale_price_audit_snapshots.line_discount_amount',
    'sale_price_audit_snapshots.effective_unit_price',
    'sale_price_audit_snapshots.discount_percent',
    'sale_price_audit_snapshots.recorded_at'
  ];
  c_new_columns CONSTANT TEXT[] := ARRAY[
    'operation_id:uuid','outbox_id:uuid','device_id:uuid',
    'detected_by_user_id:uuid','conflict_fingerprint:text',
    'resolution_request_hash:text','resolution_operation_id:uuid',
    'cancellation_reason_code:text'
  ];
  c_known_actions CONSTANT TEXT[] := ARRAY[
    'CREATE','UPDATE','DELETE','VOID','SYNC','SETTLE',
    'CONFLICT_DETECTED','CONFLICT_QUEUED','CONFLICT_OPENED',
    'CONFLICT_RESOLVED','CONFLICT_CANCELLED'
  ];
  c_known_statuses CONSTANT TEXT[] := ARRAY[
    'PENDING','QUEUED','ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE',
    'ACCEPT_DELETE','CANCELLED'
  ];
  v_item TEXT;
  v_table TEXT;
  v_col TEXT;
  v_type TEXT;
  v_actual TEXT;
  v_def TEXT;
  v_values TEXT[];
  v_dupes BIGINT;
BEGIN
  -- 1. Every required table must exist.
  FOREACH v_table IN ARRAY c_required_tables LOOP
    IF to_regclass(format('public.%I', v_table)) IS NULL THEN
      RAISE EXCEPTION 'C2 preflight failed: required table public.% is missing', v_table;
    END IF;
  END LOOP;

  -- 2. Every allowlisted snapshot column must exist in the real schema.
  FOREACH v_item IN ARRAY c_allowed_columns LOOP
    v_table := split_part(v_item, '.', 1);
    v_col := split_part(v_item, '.', 2);
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns c
       WHERE c.table_schema = 'public'
         AND c.table_name = v_table
         AND c.column_name = v_col
    ) THEN
      RAISE EXCEPTION 'C2 preflight failed: allowlisted column %.% is missing',
        v_table, v_col;
    END IF;

    -- 2b. A snapshot holds scalar values only. A JSON, array or binary column
    -- would copy a nested document or bytes into a conflict snapshot.
    IF EXISTS (
      SELECT 1 FROM information_schema.columns c
       WHERE c.table_schema = 'public'
         AND c.table_name = v_table
         AND c.column_name = v_col
         AND (c.data_type IN ('json', 'jsonb', 'ARRAY', 'bytea')
              OR c.udt_name LIKE '\_%')
    ) THEN
      RAISE EXCEPTION 'C2 preflight failed: allowlisted column %.% is not a scalar column',
        v_table, v_col;
    END IF;
  END LOOP;

  -- 3. New sync_conflicts columns, when they already exist, keep the expected type.
  FOREACH v_item IN ARRAY c_new_columns LOOP
    v_col := split_part(v_item, ':', 1);
    v_type := split_part(v_item, ':', 2);
    SELECT c.data_type INTO v_actual
      FROM information_schema.columns c
     WHERE c.table_schema = 'public'
       AND c.table_name = 'sync_conflicts'
       AND c.column_name = v_col;
    IF FOUND AND v_actual IS DISTINCT FROM v_type THEN
      RAISE EXCEPTION 'C2 preflight failed: sync_conflicts.% has type %, expected %',
        v_col, v_actual, v_type;
    END IF;
  END LOOP;

  -- 4. The hashing helper must exist.
  IF to_regprocedure('public.atack_digest(bytea,text)') IS NULL THEN
    RAISE EXCEPTION 'C2 preflight failed: public.atack_digest(bytea,text) is missing';
  END IF;

  -- 5. The resolution_status list is the expected old or new list. No value is removed.
  SELECT pg_get_constraintdef(c.oid) INTO v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'public.sync_conflicts'::regclass
     AND c.conname = 'sync_conflicts_resolution_status_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'C2 preflight failed: sync_conflicts_resolution_status_check is missing';
  END IF;
  SELECT array_agg(m[1]) INTO v_values
    FROM regexp_matches(v_def, '''([A-Z_]+)''', 'g') AS m;
  IF v_values IS NULL
     OR NOT (v_values @> ARRAY['PENDING','ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE','ACCEPT_DELETE']) THEN
    RAISE EXCEPTION 'C2 preflight failed: resolution_status values are not the expected list: %', v_values;
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_values) AS x(v) WHERE x.v <> ALL (c_known_statuses)) THEN
    RAISE EXCEPTION 'C2 preflight failed: resolution_status has an unknown value: %', v_values;
  END IF;

  -- 6. One pending decision per target must still be enforced by the unique index.
  IF to_regclass('public.uq_sync_conflicts_one_pending_target') IS NULL THEN
    RAISE EXCEPTION 'C2 preflight failed: uq_sync_conflicts_one_pending_target is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indexrelid = 'public.uq_sync_conflicts_one_pending_target'::regclass
       AND i.indisunique
       AND i.indpred IS NOT NULL
       AND pg_get_expr(i.indpred, i.indrelid) LIKE '%PENDING%'
  ) THEN
    RAISE EXCEPTION 'C2 preflight failed: the single-PENDING index is not unique on PENDING rows';
  END IF;

  -- 7. The audit action list is the known six values, or already the known eleven.
  SELECT pg_get_constraintdef(c.oid) INTO v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'public.audit_logs'::regclass
     AND c.conname = 'audit_logs_action_check';
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'C2 preflight failed: audit_logs_action_check is missing';
  END IF;
  SELECT array_agg(m[1]) INTO v_values
    FROM regexp_matches(v_def, '''([A-Z_]+)''', 'g') AS m;
  IF v_values IS NULL
     OR NOT (v_values @> ARRAY['CREATE','UPDATE','DELETE','VOID','SYNC','SETTLE']) THEN
    RAISE EXCEPTION 'C2 preflight failed: a current audit action is missing: %', v_values;
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_values) AS x(v) WHERE x.v <> ALL (c_known_actions)) THEN
    RAISE EXCEPTION 'C2 preflight failed: audit_logs.action has an unknown value that a rebuild would drop: %',
      v_values;
  END IF;

  -- 8. Existing fingerprints must be complete and unique before NOT NULL or the unique index.
  IF EXISTS (
    SELECT 1 FROM information_schema.columns c
     WHERE c.table_schema = 'public'
       AND c.table_name = 'sync_conflicts'
       AND c.column_name = 'conflict_fingerprint'
  ) THEN
    IF EXISTS (SELECT 1 FROM public.sync_conflicts WHERE conflict_fingerprint IS NULL) THEN
      RAISE EXCEPTION 'C2 preflight failed: a sync_conflicts row has a NULL conflict_fingerprint';
    END IF;
    SELECT count(*) INTO v_dupes
      FROM (
        SELECT 1
          FROM public.sync_conflicts
         GROUP BY store_id, conflict_fingerprint
        HAVING count(*) > 1
      ) AS d;
    IF v_dupes > 0 THEN
      RAISE EXCEPTION 'C2 preflight failed: % duplicate conflict_fingerprint groups exist', v_dupes;
    END IF;
  END IF;

  -- 9. Existing reason text must already satisfy the new length rule (5 to 500).
  IF EXISTS (
    SELECT 1 FROM public.sync_conflicts
     WHERE resolution_notes IS NOT NULL
       AND (length(btrim(resolution_notes)) < 5 OR length(btrim(resolution_notes)) > 500)
  ) THEN
    RAISE EXCEPTION 'C2 preflight failed: a sync_conflicts reason is outside 5-500 characters';
  END IF;

  -- 10. If the events table already exists, its required shape is unchanged.
  IF to_regclass('public.sync_conflict_events') IS NOT NULL THEN
    FOREACH v_col IN ARRAY ARRAY[
      'id','store_id','conflict_id','event_type','actor_user_id','device_id',
      'reason_code','reason_text','status_before','status_after','created_at'
    ] LOOP
      IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns c
         WHERE c.table_schema = 'public'
           AND c.table_name = 'sync_conflict_events'
           AND c.column_name = v_col
      ) THEN
        RAISE EXCEPTION 'C2 preflight failed: sync_conflict_events.% is missing', v_col;
      END IF;
    END LOOP;
  END IF;
END;
$c2_preflight$;

REVOKE ALL ON FUNCTION public.assert_phase_a_c2_preconditions()
  FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
