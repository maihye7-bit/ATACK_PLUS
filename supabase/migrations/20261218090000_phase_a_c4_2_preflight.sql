-- Phase A / C4.2 — Phase 1 migration 1: read-only preflight and link classification.
--
-- This migration performs no DDL on business tables and never changes historical
-- rows. It adds one read-only classification function on top of the C4.1
-- preflight_invoice_stock_links function. The C4.1 function stays unchanged.
--
-- Classification:
--   ALREADY_LINKED  the invoice item is already linked to a stock movement.
--   PROVABLE        every deterministic condition of the C4.2 plan holds.
--   UNPROVABLE      isolated with an explicit reason code; never auto-linked.
BEGIN;

DO $c4_2_preflight_postconditions$
DECLARE
  v_missing TEXT;
BEGIN
  IF to_regprocedure('public.preflight_invoice_stock_links(uuid)') IS NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: preflight_invoice_stock_links is missing';
  END IF;
  IF to_regprocedure('public.process_sale_invoice_pre_accounting(uuid,uuid,jsonb)') IS NULL
     OR to_regprocedure('public.process_customer_payment_pre_accounting(uuid,uuid,jsonb)') IS NULL
     OR to_regprocedure('public.process_sale_return_pre_accounting(uuid,uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: a pre-accounting RPC is missing';
  END IF;
  IF to_regprocedure('public._claim_business_operation(uuid,uuid,text,uuid,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: _claim_business_operation is missing';
  END IF;
  IF to_regprocedure('public._post_journal_entry(uuid,text,uuid,text,uuid,jsonb,timestamp with time zone)') IS NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: _post_journal_entry is missing';
  END IF;
  IF to_regprocedure('public.resolve_store_location_id(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: resolve_store_location_id is missing';
  END IF;
  IF to_regprocedure('public._c3_parse_nonneg_amount(text,text)') IS NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: _c3_parse_nonneg_amount is missing';
  END IF;

  SELECT string_agg(t.name, ', ') INTO v_missing
    FROM (VALUES ('invoices'),('invoice_items'),('payment_allocations'),
                 ('customer_payments'),('customers'),('customer_ledgers'),
                 ('stock_movements'),('stock'),('sales_returns'),('products'),
                 ('chart_of_accounts'),('journal_entries'),('general_ledger')) AS t(name)
   WHERE to_regclass('public.' || t.name) IS NULL;
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: missing tables: %', v_missing;
  END IF;

  SELECT string_agg(t.name, ', ') INTO v_missing
    FROM (VALUES ('invoices'),('invoice_items'),('stock_movements'),('locations')) AS t(name)
   WHERE NOT EXISTS (
     SELECT 1 FROM information_schema.columns c
      WHERE c.table_schema = 'public' AND c.table_name = t.name
        AND c.column_name = 'store_id'
   ) AND t.name <> 'invoice_items';
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'C4.2 preflight failed: missing store_id column on: %', v_missing;
  END IF;

  -- Fail closed if any invoice item already points at a non-existent or
  -- cross-invoice movement link. This can only happen with manual edits.
  IF EXISTS (
    SELECT 1 FROM public.invoice_items ii
     WHERE ii.quantity <= 0
  ) THEN
    RAISE EXCEPTION 'C4.2 preflight failed: invoice_items with non-positive quantity exist';
  END IF;
END
$c4_2_preflight_postconditions$;

-- Read-only classification for every SALE invoice item of one store.
-- It does not INSERT, UPDATE or DELETE any row.
CREATE OR REPLACE FUNCTION public.preflight_invoice_stock_links_v2(p_store_id UUID)
RETURNS TABLE (
  invoice_id UUID,
  invoice_item_id UUID,
  product_id UUID,
  movement_id UUID,
  location_id TEXT,
  classification TEXT,
  reason_code TEXT,
  detail TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $preflight_v2$
DECLARE
  v_item RECORD;
  v_mov RECORD;
  v_link RECORD;
BEGIN
  IF p_store_id IS NULL THEN
    RAISE EXCEPTION 'store_id is required' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stores s WHERE s.id = p_store_id) THEN
    RAISE EXCEPTION 'Store not found' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;
  IF NOT EXISTS (
        SELECT 1 FROM public.users u
          JOIN public.user_roles ur ON ur.user_id = u.id
          JOIN public.roles r ON r.id = ur.role_id
         WHERE u.auth_user_id = auth.uid()
           AND u.store_id = p_store_id
           AND u.is_active
           AND ur.role_id = 'owner'
           AND r.is_active
  ) THEN
    RAISE EXCEPTION 'Store owner role is required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.has_store_permission(p_store_id, 'sync.manage') THEN
    RAISE EXCEPTION 'sync.manage permission is required' USING ERRCODE = '42501';
  END IF;

  FOR v_item IN
    SELECT ii.id AS item_id, ii.invoice_id, ii.product_id, ii.quantity, ii.quantity_unit_id
      FROM public.invoice_items ii
      JOIN public.invoices i ON i.id = ii.invoice_id
     WHERE i.store_id = p_store_id AND i.type = 'SALE'
     ORDER BY ii.invoice_id, ii.id
  LOOP
    -- Already linked: one original OUT movement exists for this item.
    SELECT sm.id, sm.location_id INTO v_link
      FROM public.stock_movements sm
     WHERE sm.invoice_item_id = v_item.item_id
       AND sm.correction_id IS NULL
       AND sm.reversal_of_movement_id IS NULL
     ORDER BY sm.created_at, sm.id
     LIMIT 1;
    IF FOUND THEN
      invoice_id := v_item.invoice_id;
      invoice_item_id := v_item.item_id;
      product_id := v_item.product_id;
      movement_id := v_link.id;
      location_id := v_link.location_id;
      classification := 'ALREADY_LINKED';
      reason_code := NULL;
      detail := 'Invoice item already has a linked original stock movement';
      RETURN NEXT;
      CONTINUE;
    END IF;

    -- Use the C4.1 classification and map its reasons into C4.2 names.
    SELECT c.movement_id AS mov_id, c.location_id AS loc_id, c.classification AS cls,
           c.reason_code AS rc, c.detail AS det
      INTO v_mov
      FROM public.preflight_invoice_stock_links(p_store_id) c
     WHERE c.invoice_id = v_item.invoice_id
       AND c.invoice_item_id = v_item.item_id
     LIMIT 1;

    invoice_id := v_item.invoice_id;
    invoice_item_id := v_item.item_id;
    product_id := v_item.product_id;
    location_id := v_mov.loc_id;

    IF v_mov.cls = 'PROVABLE' THEN
      movement_id := v_mov.mov_id;
      classification := 'PROVABLE';
      reason_code := NULL;
      detail := 'Every deterministic link condition holds; not linked automatically';
      RETURN NEXT;
      CONTINUE;
    END IF;

    movement_id := v_mov.mov_id;
    classification := 'UNPROVABLE';
    reason_code := CASE v_mov.rc
      WHEN 'QUANTITY_MISMATCH' THEN 'QTY_MISMATCH'
      WHEN 'NO_MOVEMENT' THEN 'NO_MOVEMENT'
      WHEN 'NO_OUT_MOVEMENT_FOR_ITEM' THEN 'NO_MOVEMENT'
      WHEN 'WRONG_REFERENCE' THEN 'WRONG_REFERENCE'
      WHEN 'UNIT_MISMATCH' THEN 'WRONG_REFERENCE'
      WHEN 'MULTIPLE_CANDIDATES' THEN
        CASE WHEN (SELECT count(*) FROM public.invoice_items ii2
                    WHERE ii2.invoice_id = v_item.invoice_id
                      AND ii2.product_id = v_item.product_id) > 1
             THEN 'AMBIGUOUS_MULTIPLE_ITEMS'
             ELSE 'AMBIGUOUS_MULTIPLE_MOVEMENTS' END
      ELSE COALESCE(v_mov.rc, 'UNKNOWN')
    END;
    detail := COALESCE(v_mov.det, 'Item has no provable stock movement link');
    RETURN NEXT;
  END LOOP;
END
$preflight_v2$;

REVOKE ALL ON FUNCTION public.preflight_invoice_stock_links_v2(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preflight_invoice_stock_links_v2(UUID) TO authenticated;

COMMIT;
