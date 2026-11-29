-- Stage 5: transactional Change Log cursor rollback regression.
-- Disposable PostgreSQL CI database only; no persistent database is touched.
BEGIN;

DO $fixture_preflight$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.stores
     WHERE id='10000000-0000-4000-8000-000000000001'::uuid
  ) THEN
    RAISE EXCEPTION 'Stage 5 rollback fixture store is missing';
  END IF;
END
$fixture_preflight$;

-- Capture the committed counter before a deliberately rolled-back Change Log write.
SELECT set_config(
  'atack_test.stage5_base_cursor',
  COALESCE((
    SELECT last_cursor::text
      FROM public.store_sync_counters
     WHERE store_id='10000000-0000-4000-8000-000000000001'::uuid
  ),'0'),
  TRUE
);

SAVEPOINT stage5_change_log_write;

SELECT public.log_change(
  '10000000-0000-4000-8000-000000000001'::uuid,
  'products',
  '99500000-0000-4000-8000-000000000051'::uuid,
  'UPDATE',
  NULL,
  jsonb_build_object(
    'id','99500000-0000-4000-8000-000000000051',
    'store_id','10000000-0000-4000-8000-000000000001',
    'name','Stage 5 deliberately rolled-back event'
  )
);

ROLLBACK TO SAVEPOINT stage5_change_log_write;

DO $assert_rollback$
DECLARE
  v_expected BIGINT := current_setting('atack_test.stage5_base_cursor')::BIGINT;
  v_actual BIGINT;
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.change_log
     WHERE store_id='10000000-0000-4000-8000-000000000001'::uuid
       AND table_name='products'
       AND record_uuid='99500000-0000-4000-8000-000000000051'::uuid
  ) THEN
    RAISE EXCEPTION 'Rolled-back Change Log event remained visible';
  END IF;

  SELECT COALESCE((
    SELECT last_cursor FROM public.store_sync_counters
     WHERE store_id='10000000-0000-4000-8000-000000000001'::uuid
  ),0) INTO v_actual;

  IF v_actual IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'Rolled-back Change Log write consumed a committed cursor: expected %, actual %',
      v_expected,v_actual;
  END IF;

  RAISE NOTICE 'PASS: rolled-back Change Log write leaves neither a committed event nor a phantom cursor';
END
$assert_rollback$;

-- Every entity exposed by the final Pull allowlist must have an enabled
-- AFTER ROW Change Log trigger; otherwise changes can silently bypass sync.
DO $pull_event_coverage$
DECLARE
  expected_tables TEXT[] := ARRAY[
    'stores','products','customers','suppliers','purchases','invoices',
    'sales_returns','customer_payments','supplier_payments','stock_movements',
    'categories','brands','product_units','stock','purchase_items',
    'customer_ledgers','payment_allocations','invoice_items','supplier_ledger',
    'return_items','expenses','revenues','purchase_returns','purchase_return_items',
    'stock_adjustments','inventory_batches','stock_alerts','chart_of_accounts',
    'journal_entries','general_ledger','purchase_receipts','purchase_receipt_items',
    'stock_transfers','stock_transfer_items','stock_transfer_events',
    'stock_count_sessions','stock_count_items','stock_count_events',
    'purchase_closures','purchase_closure_items','purchase_amendments',
    'tombstones','locations'
  ];
  pull_definition TEXT := pg_get_functiondef(
    'public.get_unsynced_records_page(uuid,text,text,text)'::regprocedure
  );
  v_missing_triggers TEXT[];
  v_missing_allowlist TEXT[];
  v_table TEXT;
BEGIN
  SELECT array_agg(x.table_name ORDER BY x.table_name)
    INTO v_missing_triggers
    FROM unnest(expected_tables) AS x(table_name)
   WHERE NOT EXISTS (
     SELECT 1
       FROM pg_trigger t
       JOIN pg_class c ON c.oid=t.tgrelid
       JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public'
        AND c.relname=x.table_name
        AND t.tgfoid='public.trg_log_change()'::regprocedure
        AND t.tgenabled<>'D'
        AND (t.tgtype & 1)=1
        AND (t.tgtype & 2)=0
        AND (t.tgtype & 28)<>0
   );

  FOREACH v_table IN ARRAY expected_tables LOOP
    IF position(quote_literal(v_table) IN pull_definition)=0 THEN
      v_missing_allowlist := array_append(v_missing_allowlist,v_table);
    END IF;
  END LOOP;

  IF v_missing_triggers IS NOT NULL THEN
    RAISE EXCEPTION 'Pull-allowlisted tables lack enabled AFTER ROW Change Log triggers: %',
      array_to_string(v_missing_triggers,', ');
  END IF;
  IF v_missing_allowlist IS NOT NULL THEN
    RAISE EXCEPTION 'Change Log source tables are missing from final Pull allowlist: %',
      array_to_string(v_missing_allowlist,', ');
  END IF;

  RAISE NOTICE 'PASS: every final Pull-allowlisted entity has an enabled Change Log trigger';
END
$pull_event_coverage$;

ROLLBACK;
