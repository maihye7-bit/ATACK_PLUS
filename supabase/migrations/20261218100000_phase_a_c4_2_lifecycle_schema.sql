-- Phase A / C4.2 — Phase 1 migration 2: invoice lifecycle schema.
-- Adds versions, correction documents, effective lines, stock-movement links,
-- journal source types and the conditional 2120 refund liability account.
-- Every addition is guarded so that the migration can be re-applied.
BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Invoice versions.
-- ---------------------------------------------------------------------------
ALTER TABLE public.invoices
  ADD COLUMN IF NOT EXISTS billing_version INTEGER NOT NULL DEFAULT 1 CHECK (billing_version >= 1),
  ADD COLUMN IF NOT EXISTS settlement_version INTEGER NOT NULL DEFAULT 1 CHECK (settlement_version >= 1);

UPDATE public.invoices
   SET billing_version = COALESCE(billing_version, 1),
       settlement_version = COALESCE(settlement_version, 1)
 WHERE billing_version IS NULL OR settlement_version IS NULL;

DO $unique_keys$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.invoices'::regclass AND conname = 'uq_invoices_id_store'
  ) THEN
    ALTER TABLE public.invoices ADD CONSTRAINT uq_invoices_id_store UNIQUE (id, store_id);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.invoice_items'::regclass AND conname = 'uq_invoice_items_id_invoice'
  ) THEN
    ALTER TABLE public.invoice_items ADD CONSTRAINT uq_invoice_items_id_invoice UNIQUE (id, invoice_id);
  END IF;
END
$unique_keys$;

-- ---------------------------------------------------------------------------
-- 2. Correction documents and their child rows.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.invoice_correction_documents (
  id UUID PRIMARY KEY,
  store_id UUID NOT NULL REFERENCES public.stores(id) ON DELETE RESTRICT,
  invoice_id UUID NOT NULL,
  correction_type TEXT NOT NULL CHECK (correction_type IN ('VOID', 'AMENDMENT', 'SETTLEMENT_REVERSAL')),
  operation_id UUID NOT NULL,
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  expected_billing_version INTEGER NOT NULL CHECK (expected_billing_version >= 1),
  expected_settlement_version INTEGER NOT NULL CHECK (expected_settlement_version >= 1),
  billing_version_before INTEGER NOT NULL,
  billing_version_after INTEGER NOT NULL,
  settlement_version_before INTEGER NOT NULL,
  settlement_version_after INTEGER NOT NULL,
  total_before NUMERIC(18,4) NOT NULL,
  total_after NUMERIC(18,4) NOT NULL,
  paid_before NUMERIC(18,4) NOT NULL DEFAULT 0,
  paid_after NUMERIC(18,4) NOT NULL DEFAULT 0,
  remaining_before NUMERIC(18,4) NOT NULL DEFAULT 0,
  remaining_after NUMERIC(18,4) NOT NULL DEFAULT 0,
  reversed_allocations_total NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK (reversed_allocations_total >= 0),
  settlement_target TEXT CHECK (settlement_target IN ('CREDIT', 'REFUND')),
  credit_amount NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK (credit_amount >= 0),
  refund_amount NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK (refund_amount >= 0),
  reason TEXT NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 5 AND 500),
  before_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  after_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_by UUID NOT NULL REFERENCES public.users(id),
  device_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (store_id, operation_id),
  UNIQUE (id, store_id),
  CONSTRAINT fk_icd_invoice_store FOREIGN KEY (invoice_id, store_id)
    REFERENCES public.invoices(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT icd_settlement_target_amounts CHECK (
    (settlement_target IS NULL AND credit_amount = 0 AND refund_amount = 0)
    OR (settlement_target = 'CREDIT' AND credit_amount > 0 AND refund_amount = 0)
    OR (settlement_target = 'REFUND' AND refund_amount > 0 AND credit_amount = 0)
  )
);

CREATE INDEX IF NOT EXISTS idx_icd_invoice ON public.invoice_correction_documents(invoice_id, created_at);
CREATE INDEX IF NOT EXISTS idx_icd_store_type ON public.invoice_correction_documents(store_id, correction_type);

CREATE TABLE IF NOT EXISTS public.invoice_line_revisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL,
  correction_id UUID NOT NULL,
  invoice_id UUID NOT NULL,
  invoice_item_id UUID NOT NULL,
  action TEXT NOT NULL CHECK (action IN ('ADD', 'REMOVE', 'CHANGE_QTY', 'CHANGE_PRICE', 'CHANGE_DISCOUNT')),
  old_quantity NUMERIC(18,4),
  new_quantity NUMERIC(18,4),
  old_unit_price NUMERIC(18,4),
  new_unit_price NUMERIC(18,4),
  old_discount_amount NUMERIC(18,4),
  new_discount_amount NUMERIC(18,4),
  old_line_total NUMERIC(18,4),
  new_line_total NUMERIC(18,4),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT uq_invoice_line_revisions_correction_item UNIQUE (correction_id, invoice_item_id),
  CONSTRAINT fk_ilr_correction_store FOREIGN KEY (correction_id, store_id)
    REFERENCES public.invoice_correction_documents(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_ilr_item_invoice FOREIGN KEY (invoice_item_id, invoice_id)
    REFERENCES public.invoice_items(id, invoice_id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_ilr_invoice ON public.invoice_line_revisions(invoice_id, invoice_item_id);

CREATE TABLE IF NOT EXISTS public.invoice_settlement_reversal_lines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL,
  correction_id UUID NOT NULL,
  invoice_id UUID NOT NULL,
  allocation_id UUID NOT NULL UNIQUE,
  payment_id UUID NOT NULL,
  amount NUMERIC(18,4) NOT NULL CHECK (amount > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT uq_isrl_correction_allocation UNIQUE (correction_id, allocation_id),
  CONSTRAINT fk_isrl_correction_store FOREIGN KEY (correction_id, store_id)
    REFERENCES public.invoice_correction_documents(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_isrl_allocation FOREIGN KEY (allocation_id)
    REFERENCES public.payment_allocations(id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_isrl_invoice ON public.invoice_settlement_reversal_lines(invoice_id, created_at);
CREATE INDEX IF NOT EXISTS idx_isrl_payment ON public.invoice_settlement_reversal_lines(payment_id);

CREATE TABLE IF NOT EXISTS public.invoice_refund_obligations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  store_id UUID NOT NULL,
  invoice_id UUID NOT NULL,
  correction_id UUID NOT NULL UNIQUE,
  amount NUMERIC(18,4) NOT NULL CHECK (amount > 0),
  status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'PAID')),
  payout_operation_id UUID,
  payout_method TEXT CHECK (payout_method IN ('CASH', 'CARD', 'BANK_TRANSFER', 'MOBILE')),
  paid_by UUID REFERENCES public.users(id) ON DELETE RESTRICT,
  paid_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT uq_invoice_refund_obligations_payout UNIQUE (store_id, payout_operation_id),
  CONSTRAINT fk_iro_correction_store FOREIGN KEY (correction_id, store_id)
    REFERENCES public.invoice_correction_documents(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT fk_iro_invoice_store FOREIGN KEY (invoice_id, store_id)
    REFERENCES public.invoices(id, store_id) ON DELETE RESTRICT,
  CONSTRAINT iro_paid_state CHECK (
    (status = 'OPEN' AND payout_operation_id IS NULL AND payout_method IS NULL
       AND paid_by IS NULL AND paid_at IS NULL)
    OR (status = 'PAID' AND payout_operation_id IS NOT NULL AND payout_method IS NOT NULL
       AND paid_by IS NOT NULL AND paid_at IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_iro_open ON public.invoice_refund_obligations(store_id) WHERE status = 'OPEN';

-- Immutability guards.
CREATE OR REPLACE FUNCTION public._c4_2_forbid_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $forbid_mutation$
BEGIN
  RAISE EXCEPTION '% rows are immutable in C4.2', TG_TABLE_NAME USING ERRCODE = '55000';
END
$forbid_mutation$;

DROP TRIGGER IF EXISTS trg_icd_immutable ON public.invoice_correction_documents;
CREATE TRIGGER trg_icd_immutable
BEFORE UPDATE OR DELETE ON public.invoice_correction_documents
FOR EACH ROW EXECUTE FUNCTION public._c4_2_forbid_mutation();

DROP TRIGGER IF EXISTS trg_ilr_immutable ON public.invoice_line_revisions;
CREATE TRIGGER trg_ilr_immutable
BEFORE UPDATE OR DELETE ON public.invoice_line_revisions
FOR EACH ROW EXECUTE FUNCTION public._c4_2_forbid_mutation();

DROP TRIGGER IF EXISTS trg_isrl_immutable ON public.invoice_settlement_reversal_lines;
CREATE TRIGGER trg_isrl_immutable
BEFORE UPDATE OR DELETE ON public.invoice_settlement_reversal_lines
FOR EACH ROW EXECUTE FUNCTION public._c4_2_forbid_mutation();

CREATE OR REPLACE FUNCTION public._c4_2_guard_refund_obligation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $guard_obligation$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'invoice_refund_obligations rows cannot be deleted' USING ERRCODE = '55000';
  END IF;
  IF OLD.status <> 'OPEN' OR NEW.status <> 'PAID'
     OR NEW.store_id IS DISTINCT FROM OLD.store_id
     OR NEW.invoice_id IS DISTINCT FROM OLD.invoice_id
     OR NEW.correction_id IS DISTINCT FROM OLD.correction_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'invoice refund obligation allows only OPEN -> PAID once' USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END
$guard_obligation$;

DROP TRIGGER IF EXISTS trg_iro_guard ON public.invoice_refund_obligations;
CREATE TRIGGER trg_iro_guard
BEFORE UPDATE OR DELETE ON public.invoice_refund_obligations
FOR EACH ROW EXECUTE FUNCTION public._c4_2_guard_refund_obligation();

-- ---------------------------------------------------------------------------
-- 3. Invoice item link to the correction that created it.
-- ---------------------------------------------------------------------------
ALTER TABLE public.invoice_items
  ADD COLUMN IF NOT EXISTS created_by_correction_id UUID
    REFERENCES public.invoice_correction_documents(id) ON DELETE RESTRICT;

-- ---------------------------------------------------------------------------
-- 4. Stock movement links, indexes and validation triggers.
-- ---------------------------------------------------------------------------
ALTER TABLE public.stock_movements
  ADD COLUMN IF NOT EXISTS invoice_item_id UUID REFERENCES public.invoice_items(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS correction_id UUID REFERENCES public.invoice_correction_documents(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS reversal_of_movement_id UUID REFERENCES public.stock_movements(id) ON DELETE RESTRICT;

DO $stock_checks$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.stock_movements'::regclass
                    AND conname = 'stock_movements_c4_2_reversal_check') THEN
    ALTER TABLE public.stock_movements
      ADD CONSTRAINT stock_movements_c4_2_reversal_check CHECK (
        reversal_of_movement_id IS NULL
        OR (correction_id IS NOT NULL
            AND reversal_of_movement_id <> id
            AND type IN ('RETURN_IN', 'RETURN_OUT'))
      );
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.stock_movements'::regclass
                    AND conname = 'stock_movements_c4_2_correction_check') THEN
    ALTER TABLE public.stock_movements
      ADD CONSTRAINT stock_movements_c4_2_correction_check CHECK (
        correction_id IS NULL OR invoice_item_id IS NOT NULL
      );
  END IF;
END
$stock_checks$;

DROP INDEX IF EXISTS public.uq_stock_movements_original_invoice_item;

DROP INDEX IF EXISTS public.uq_stock_movements_reversal_of;

CREATE UNIQUE INDEX IF NOT EXISTS uq_stock_movements_correction_item
  ON public.stock_movements(correction_id, invoice_item_id)
  WHERE correction_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_stock_movements_correction
  ON public.stock_movements(correction_id) WHERE correction_id IS NOT NULL;

-- Derive the invoice item link for new sale movements when the mapping is
-- unambiguous. Historical rows are never touched by this trigger.
CREATE OR REPLACE FUNCTION public._c4_2_autolink_sale_movement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $autolink$
DECLARE
  v_count INTEGER;
  v_item_id UUID;
BEGIN
  IF NEW.invoice_item_id IS NOT NULL OR NEW.correction_id IS NOT NULL
     OR NEW.reversal_of_movement_id IS NOT NULL
     OR NEW.reference_type IS DISTINCT FROM 'invoice'
     OR NEW.type IS DISTINCT FROM 'OUT' THEN
    RETURN NEW;
  END IF;

  SELECT count(*) INTO v_count
    FROM public.invoice_items ii
    JOIN public.products p ON p.id = ii.product_id
    LEFT JOIN public.product_units pu
      ON pu.product_id = ii.product_id AND pu.unit_id = ii.quantity_unit_id
   WHERE ii.invoice_id = NEW.reference_id
     AND ii.product_id = NEW.product_id
     AND NEW.quantity = ii.quantity *
         CASE WHEN ii.quantity_unit_id = p.primary_unit_id THEN 1 ELSE pu.conversion_factor END;

  IF v_count = 1 THEN
    SELECT ii.id INTO v_item_id
      FROM public.invoice_items ii
      JOIN public.products p ON p.id = ii.product_id
      LEFT JOIN public.product_units pu
        ON pu.product_id = ii.product_id AND pu.unit_id = ii.quantity_unit_id
     WHERE ii.invoice_id = NEW.reference_id
       AND ii.product_id = NEW.product_id
       AND NEW.quantity = ii.quantity *
           CASE WHEN ii.quantity_unit_id = p.primary_unit_id THEN 1 ELSE pu.conversion_factor END
     LIMIT 1;
    IF NOT EXISTS (
      SELECT 1 FROM public.stock_movements sm
       WHERE sm.invoice_item_id = v_item_id
         AND sm.correction_id IS NULL AND sm.reversal_of_movement_id IS NULL
    ) THEN
      NEW.invoice_item_id := v_item_id;
    END IF;
  END IF;
  RETURN NEW;
END
$autolink$;

DROP TRIGGER IF EXISTS trg_stock_movements_c4_2_autolink ON public.stock_movements;
CREATE TRIGGER trg_stock_movements_c4_2_autolink
BEFORE INSERT ON public.stock_movements
FOR EACH ROW EXECUTE FUNCTION public._c4_2_autolink_sale_movement();

CREATE OR REPLACE FUNCTION public._c4_2_validate_stock_movement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $validate_movement$
DECLARE
  v_item RECORD;
  v_doc RECORD;
  v_orig RECORD;
  v_store UUID;
  v_reversed_qty NUMERIC(18,4);
BEGIN
  IF NEW.invoice_item_id IS NULL AND NEW.correction_id IS NULL AND NEW.reversal_of_movement_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF NEW.invoice_item_id IS NULL THEN
    RAISE EXCEPTION 'C4.2 stock movement requires invoice_item_id' USING ERRCODE = '23514';
  END IF;

  SELECT ii.id, ii.invoice_id, ii.product_id, i.store_id
    INTO v_item
    FROM public.invoice_items ii
    JOIN public.invoices i ON i.id = ii.invoice_id
   WHERE ii.id = NEW.invoice_item_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice item % does not exist', NEW.invoice_item_id USING ERRCODE = '23503';
  END IF;
  IF v_item.product_id IS DISTINCT FROM NEW.product_id THEN
    RAISE EXCEPTION 'Stock movement product does not match its invoice item' USING ERRCODE = '23514';
  END IF;
  IF NEW.reference_type IS DISTINCT FROM 'invoice' OR NEW.reference_id IS DISTINCT FROM v_item.invoice_id THEN
    RAISE EXCEPTION 'Linked stock movement must reference its invoice' USING ERRCODE = '23514';
  END IF;
  v_store := v_item.store_id;
  IF NEW.store_id IS NOT NULL AND NEW.store_id IS DISTINCT FROM v_store THEN
    RAISE EXCEPTION 'Stock movement store does not match its invoice' USING ERRCODE = '23514';
  END IF;

  IF NEW.correction_id IS NOT NULL THEN
    SELECT d.id, d.store_id, d.invoice_id, d.correction_type
      INTO v_doc
      FROM public.invoice_correction_documents d
     WHERE d.id = NEW.correction_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Correction document % does not exist', NEW.correction_id USING ERRCODE = '23503';
    END IF;
    IF v_doc.store_id IS DISTINCT FROM v_store OR v_doc.invoice_id IS DISTINCT FROM v_item.invoice_id THEN
      RAISE EXCEPTION 'Correction document does not belong to this invoice and store' USING ERRCODE = '23514';
    END IF;
  END IF;

  IF NEW.reversal_of_movement_id IS NOT NULL THEN
    -- Lock the original movement so two concurrent reversals serialise and the
    -- quantity check below sees the committed reversed quantity.
    SELECT * INTO v_orig FROM public.stock_movements
     WHERE id = NEW.reversal_of_movement_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Reversed stock movement does not exist' USING ERRCODE = '23503';
    END IF;
    IF v_orig.reversal_of_movement_id IS NOT NULL
       OR v_orig.reference_type IS DISTINCT FROM 'invoice' OR v_orig.type IS DISTINCT FROM 'OUT' THEN
      RAISE EXCEPTION 'Only an original or added-item OUT movement can be reversed' USING ERRCODE = '23514';
    END IF;
    IF v_orig.invoice_item_id IS DISTINCT FROM NEW.invoice_item_id
       OR v_orig.product_id IS DISTINCT FROM NEW.product_id
       OR v_orig.store_id IS DISTINCT FROM v_store THEN
      RAISE EXCEPTION 'Reversal movement does not match the original movement item' USING ERRCODE = '23514';
    END IF;
    IF NEW.type IS DISTINCT FROM 'RETURN_IN'
       OR NEW.cost_per_unit IS DISTINCT FROM v_orig.cost_per_unit
       OR NEW.unit_id IS DISTINCT FROM v_orig.unit_id
       OR NEW.location_id IS DISTINCT FROM v_orig.location_id THEN
      RAISE EXCEPTION 'Reversal must be RETURN_IN with the original cost, unit and location' USING ERRCODE = '23514';
    END IF;
    SELECT COALESCE(SUM(sm.quantity), 0) INTO v_reversed_qty
      FROM public.stock_movements sm
     WHERE sm.reversal_of_movement_id = v_orig.id AND sm.id <> NEW.id;
    IF v_reversed_qty + NEW.quantity > v_orig.quantity THEN
      RAISE EXCEPTION 'STOCK_MOVEMENT_ALREADY_REVERSED: movement % has only % reversible quantity',
        v_orig.id, v_orig.quantity - v_reversed_qty USING ERRCODE = '23505';
    END IF;
  ELSIF NEW.correction_id IS NULL THEN
    IF NEW.type IS DISTINCT FROM 'OUT' THEN
      RAISE EXCEPTION 'Original linked sale movement must be OUT' USING ERRCODE = '23514';
    END IF;
  END IF;

  RETURN NEW;
END
$validate_movement$;

DROP TRIGGER IF EXISTS trg_stock_movements_c4_2_validate ON public.stock_movements;
CREATE TRIGGER trg_stock_movements_c4_2_validate
BEFORE INSERT OR UPDATE OF invoice_item_id, correction_id, reversal_of_movement_id,
  type, reference_type, reference_id, product_id, location_id, unit_id, cost_per_unit,
  quantity, store_id
ON public.stock_movements
FOR EACH ROW EXECUTE FUNCTION public._c4_2_validate_stock_movement();

-- ---------------------------------------------------------------------------
-- 5. Effective invoice lines view.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_invoice_effective_lines AS
WITH rev AS (
  SELECT r.invoice_item_id, r.action, r.new_quantity, r.new_unit_price,
         r.new_discount_amount, r.new_line_total,
         row_number() OVER (
           PARTITION BY r.invoice_item_id, r.action
           ORDER BY d.created_at DESC, d.id DESC
         ) AS rn
    FROM public.invoice_line_revisions r
    JOIN public.invoice_correction_documents d ON d.id = r.correction_id
),
latest AS (
  SELECT invoice_item_id, action, new_quantity, new_unit_price,
         new_discount_amount, new_line_total
    FROM rev
   WHERE rn = 1
)
SELECT
  i.store_id,
  ii.invoice_id,
  ii.id AS invoice_item_id,
  ii.product_id,
  ii.quantity_unit_id,
  COALESCE(q.new_quantity, ii.quantity) AS quantity,
  COALESCE(pr.new_unit_price, ii.unit_price) AS unit_price,
  COALESCE(dc.new_discount_amount, COALESCE(ii.discount_amount, 0)) AS discount_amount,
  COALESCE(ii.cost_per_unit, 0) AS cost_per_unit,
  round(
    COALESCE(q.new_quantity, ii.quantity) * COALESCE(pr.new_unit_price, ii.unit_price)
    - COALESCE(dc.new_discount_amount, COALESCE(ii.discount_amount, 0))
  , 4) AS line_total,
  ii.batch_number,
  ii.expiry_date,
  (ii.created_by_correction_id IS NOT NULL) AS is_added,
  ii.created_by_correction_id
FROM public.invoice_items ii
JOIN public.invoices i ON i.id = ii.invoice_id
LEFT JOIN latest q ON q.invoice_item_id = ii.id AND q.action = 'CHANGE_QTY'
LEFT JOIN latest pr ON pr.invoice_item_id = ii.id AND pr.action = 'CHANGE_PRICE'
LEFT JOIN latest dc ON dc.invoice_item_id = ii.id AND dc.action = 'CHANGE_DISCOUNT'
WHERE NOT EXISTS (
  SELECT 1 FROM latest rm WHERE rm.invoice_item_id = ii.id AND rm.action = 'REMOVE'
);

-- ---------------------------------------------------------------------------
-- 6. Journal sources and reversal linkage.
-- ---------------------------------------------------------------------------
ALTER TABLE public.journal_entries
  ADD COLUMN IF NOT EXISTS reverses_journal_entry_id UUID
    REFERENCES public.journal_entries(id) ON DELETE RESTRICT;

DO $journal_source_check$
DECLARE
  v_conname TEXT;
BEGIN
  SELECT c.conname INTO v_conname
    FROM pg_constraint c
   WHERE c.conrelid = 'public.journal_entries'::regclass
     AND c.contype = 'c'
     AND pg_get_constraintdef(c.oid) LIKE '%source_type%'
   LIMIT 1;
  IF v_conname IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.journal_entries DROP CONSTRAINT %I', v_conname);
  END IF;
  ALTER TABLE public.journal_entries
    ADD CONSTRAINT journal_entries_source_type_check CHECK (
      source_type IN ('SALE','PURCHASE','RETURN','RETURN_SETTLEMENT','PAYMENT','EXPENSE',
                      'REVENUE','ADJUSTMENT','TRANSFER','INVOICE_VOID','INVOICE_AMENDMENT',
                      'SETTLEMENT_REVERSAL')
    );
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.journal_entries'::regclass
                    AND conname = 'journal_entries_reverses_check') THEN
    ALTER TABLE public.journal_entries
      ADD CONSTRAINT journal_entries_reverses_check CHECK (id <> reverses_journal_entry_id);
  END IF;
END
$journal_source_check$;

CREATE OR REPLACE FUNCTION public.validate_journal_source_same_store()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $validate_transfer_journal_source$
DECLARE
  v_store UUID; v_count INTEGER; v_store_count INTEGER; v_corr_type TEXT;
BEGIN
  IF (NEW.source_type IS NULL) <> (NEW.source_id IS NULL) THEN
    RAISE EXCEPTION 'Journal source type and source ID must both be NULL or both be set';
  END IF;
  IF NEW.source_type IS NULL THEN RETURN NEW; END IF;
  CASE NEW.source_type
    WHEN 'SALE' THEN
      SELECT store_id INTO v_store FROM public.invoices WHERE id=NEW.source_id AND type='SALE' FOR SHARE;
    WHEN 'PURCHASE' THEN
      SELECT store_id INTO v_store FROM public.purchases WHERE id=NEW.source_id FOR SHARE;
    WHEN 'EXPENSE' THEN
      SELECT store_id INTO v_store FROM public.expenses WHERE id=NEW.source_id FOR SHARE;
    WHEN 'REVENUE' THEN
      SELECT store_id INTO v_store FROM public.revenues WHERE id=NEW.source_id FOR SHARE;
    WHEN 'TRANSFER' THEN
      PERFORM 1 FROM public.purchase_receipts WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.stock_transfer_events WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT store_id FROM public.purchase_receipts WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.stock_transfer_events WHERE id=NEW.source_id
        ) AS transfer_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal transfer source must resolve to exactly one receipt or stock-transfer event';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT store_id FROM public.purchase_receipts WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.stock_transfer_events WHERE id=NEW.source_id
      ) AS transfer_sources LIMIT 1;
    WHEN 'RETURN' THEN
      PERFORM 1 FROM public.sales_returns WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.purchase_returns WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT store_id FROM public.sales_returns WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.purchase_returns WHERE id=NEW.source_id
        ) AS return_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal return source must resolve to exactly one return record';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT store_id FROM public.sales_returns WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.purchase_returns WHERE id=NEW.source_id
      ) AS return_sources LIMIT 1;
    WHEN 'RETURN_SETTLEMENT' THEN
      SELECT store_id INTO v_store FROM public.sales_returns
       WHERE id=NEW.source_id AND refund_method='OWNER_SETTLEMENT'
         AND settled_amount>0 FOR SHARE;
    WHEN 'PAYMENT' THEN
      PERFORM 1 FROM public.customer_payments WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.supplier_payments WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT c.store_id FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
           WHERE cp.id=NEW.source_id
          UNION ALL
          SELECT s.store_id FROM public.supplier_payments sp JOIN public.suppliers s ON s.id=sp.supplier_id
           WHERE sp.id=NEW.source_id
        ) AS payment_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal payment source must resolve to exactly one payment record';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT c.store_id FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
         WHERE cp.id=NEW.source_id
        UNION ALL
        SELECT s.store_id FROM public.supplier_payments sp JOIN public.suppliers s ON s.id=sp.supplier_id
         WHERE sp.id=NEW.source_id
      ) AS payment_sources LIMIT 1;
    WHEN 'ADJUSTMENT' THEN
      PERFORM 1 FROM public.stock_adjustments WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.purchase_amendments WHERE id=NEW.source_id FOR SHARE;
      PERFORM 1 FROM public.purchase_closures WHERE id=NEW.source_id FOR SHARE;
      SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
        FROM (
          SELECT store_id FROM public.stock_adjustments WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.purchase_amendments WHERE id=NEW.source_id
          UNION ALL
          SELECT store_id FROM public.purchase_closures WHERE id=NEW.source_id
        ) AS adjustment_sources;
      IF v_count<>1 OR v_store_count<>1 THEN
        RAISE EXCEPTION 'Journal adjustment source must resolve to exactly one adjustment record';
      END IF;
      SELECT store_id INTO v_store FROM (
        SELECT store_id FROM public.stock_adjustments WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.purchase_amendments WHERE id=NEW.source_id
        UNION ALL
        SELECT store_id FROM public.purchase_closures WHERE id=NEW.source_id
      ) AS adjustment_sources LIMIT 1;
    WHEN 'INVOICE_VOID', 'INVOICE_AMENDMENT', 'SETTLEMENT_REVERSAL' THEN
      v_corr_type := CASE NEW.source_type
        WHEN 'INVOICE_VOID' THEN 'VOID'
        WHEN 'INVOICE_AMENDMENT' THEN 'AMENDMENT'
        ELSE 'SETTLEMENT_REVERSAL' END;
      SELECT d.store_id INTO v_store
        FROM public.invoice_correction_documents d
       WHERE d.id = NEW.source_id AND d.correction_type = v_corr_type
       FOR SHARE;
      IF v_store IS NULL THEN
        RAISE EXCEPTION 'Journal correction source must match a correction document of type %', v_corr_type;
      END IF;
    ELSE
      RAISE EXCEPTION 'Unsupported journal source type %',NEW.source_type;
  END CASE;
  IF v_store IS NULL OR v_store IS DISTINCT FROM NEW.store_id THEN
    RAISE EXCEPTION 'Journal source must belong to the journal store';
  END IF;

  -- Reversal linkage: correction journals must reverse the invoice's SALE journal.
  IF NEW.source_type IN ('INVOICE_VOID','INVOICE_AMENDMENT','SETTLEMENT_REVERSAL') THEN
    IF NEW.reverses_journal_entry_id IS NULL THEN
      RAISE EXCEPTION 'Correction journal requires reverses_journal_entry_id';
    END IF;
    IF NOT EXISTS (
      SELECT 1
        FROM public.journal_entries re
        JOIN public.invoice_correction_documents d ON d.id = NEW.source_id
       WHERE re.id = NEW.reverses_journal_entry_id
         AND re.store_id = NEW.store_id
         AND re.source_type = 'SALE'
         AND re.source_id = d.invoice_id
    ) THEN
      RAISE EXCEPTION 'reverses_journal_entry_id must reference the SALE journal of the corrected invoice';
    END IF;
  ELSIF NEW.reverses_journal_entry_id IS NOT NULL THEN
    RAISE EXCEPTION 'Only correction journals may set reverses_journal_entry_id';
  END IF;

  RETURN NEW;
END;
$validate_transfer_journal_source$;

CREATE OR REPLACE FUNCTION public._post_journal_entry(
  p_store_id UUID,
  p_source_type TEXT,
  p_source_id UUID,
  p_description TEXT,
  p_posted_by UUID,
  p_lines JSONB,
  p_entry_date TIMESTAMPTZ DEFAULT NOW()
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $post_journal$
DECLARE
  v_id UUID;
  v_entry_no TEXT;
  v_debit NUMERIC(18,4):=0;
  v_credit NUMERIC(18,4):=0;
  v_line JSONB;
  v_account UUID;
  v_amount NUMERIC(18,4);
  v_type TEXT;
  v_existing_debit NUMERIC(18,4);
  v_existing_credit NUMERIC(18,4);
  v_existing_count INTEGER;
  v_reverses UUID;
BEGIN
  IF p_source_type NOT IN ('SALE','PURCHASE','RETURN','RETURN_SETTLEMENT','PAYMENT','EXPENSE','REVENUE',
                           'ADJUSTMENT','TRANSFER','INVOICE_VOID','INVOICE_AMENDMENT','SETTLEMENT_REVERSAL')
     OR p_source_id IS NULL OR p_posted_by IS NULL THEN
    RAISE EXCEPTION 'Invalid journal source or posting user';
  END IF;
  IF jsonb_typeof(p_lines)<>'array' OR jsonb_array_length(p_lines)<2 THEN
    RAISE EXCEPTION 'A journal requires at least two ledger lines';
  END IF;

  FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_type:=v_line->>'entry_type';
    v_amount:=(v_line->>'amount')::NUMERIC;
    IF v_type NOT IN ('DEBIT','CREDIT') OR v_amount IS NULL OR v_amount<=0 THEN
      RAISE EXCEPTION 'Invalid journal line';
    END IF;
    SELECT id INTO v_account FROM public.chart_of_accounts
      WHERE store_id=p_store_id AND account_code=v_line->>'account_code' AND is_active;
    IF v_account IS NULL THEN
      RAISE EXCEPTION 'Missing active account % for store %',v_line->>'account_code',p_store_id;
    END IF;
    IF v_type='DEBIT' THEN v_debit:=v_debit+v_amount;
    ELSE v_credit:=v_credit+v_amount; END IF;
  END LOOP;
  IF v_debit=0 OR v_debit<>v_credit THEN
    RAISE EXCEPTION 'Journal is not balanced: debit %, credit %',v_debit,v_credit
      USING ERRCODE='23514';
  END IF;

  IF p_source_type IN ('INVOICE_VOID','INVOICE_AMENDMENT','SETTLEMENT_REVERSAL') THEN
    SELECT re.id INTO v_reverses
      FROM public.journal_entries re
      JOIN public.invoice_correction_documents d ON d.id = p_source_id
     WHERE re.store_id = p_store_id
       AND re.source_type = 'SALE'
       AND re.source_id = d.invoice_id;
    IF v_reverses IS NULL THEN
      RAISE EXCEPTION 'Original SALE journal is missing for corrected invoice';
    END IF;
  END IF;

  SELECT id,total_debit,total_credit INTO v_id,v_existing_debit,v_existing_credit
    FROM public.journal_entries
   WHERE store_id=p_store_id AND source_type=p_source_type AND source_id=p_source_id;
  IF FOUND THEN
    SELECT COUNT(*) INTO v_existing_count FROM public.general_ledger WHERE journal_entry_id=v_id;
    IF v_existing_debit<>v_debit OR v_existing_credit<>v_credit
       OR v_existing_count<>jsonb_array_length(p_lines) THEN
      RAISE EXCEPTION 'Journal source %/% already exists with different posting',p_source_type,p_source_id;
    END IF;
    RETURN v_id;
  END IF;

  v_id:=gen_random_uuid();
  v_entry_no:='JE-'||to_char(COALESCE(p_entry_date,NOW()),'YYYYMMDD')||'-'||substr(replace(v_id::text,'-',''),1,12);
  INSERT INTO public.journal_entries(
    id,store_id,entry_number,entry_date,description,source_type,source_id,
    total_debit,total_credit,is_posted,posted_by,reverses_journal_entry_id
  ) VALUES (
    v_id,p_store_id,v_entry_no,COALESCE(p_entry_date,NOW()),p_description,p_source_type,p_source_id,
    v_debit,v_credit,TRUE,p_posted_by,v_reverses
  );

  FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    SELECT id INTO v_account FROM public.chart_of_accounts
      WHERE store_id=p_store_id AND account_code=v_line->>'account_code' AND is_active;
    INSERT INTO public.general_ledger(
      store_id,journal_entry_id,account_id,entry_type,amount,description,
      reference_id,reference_table,created_by
    ) VALUES (
      p_store_id,v_id,v_account,v_line->>'entry_type',(v_line->>'amount')::NUMERIC,
      COALESCE(v_line->>'description',p_description),p_source_id,p_source_type,p_posted_by
    );
  END LOOP;
  RETURN v_id;
END;
$post_journal$;

REVOKE ALL ON FUNCTION public._post_journal_entry(UUID,TEXT,UUID,TEXT,UUID,JSONB,TIMESTAMPTZ)
  FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 7. Account 2120 (Customer Refund Payables): create only if missing.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.seed_default_chart_of_accounts(p_store_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $seed_coa_c42$
BEGIN
  INSERT INTO public.chart_of_accounts(store_id,account_code,account_name,account_type,is_active)
  VALUES
    (p_store_id,'1000','Cash on Hand','CURRENT_ASSET',TRUE),
    (p_store_id,'1100','Bank Accounts','CURRENT_ASSET',TRUE),
    (p_store_id,'1110','Card Clearing','CURRENT_ASSET',TRUE),
    (p_store_id,'1120','Mobile Payment Clearing','CURRENT_ASSET',TRUE),
    (p_store_id,'1200','Inventory','ASSET',TRUE),
    (p_store_id,'1210','Goods in Transit','CURRENT_ASSET',TRUE),
    (p_store_id,'1300','Trade Receivables','CURRENT_ASSET',TRUE),
    (p_store_id,'2000','Trade Payables','CURRENT_LIABILITY',TRUE),
    (p_store_id,'2100','Customer Credit Balances','CURRENT_LIABILITY',TRUE),
    (p_store_id,'2110','Unsettled Anonymous Customer Returns','CURRENT_LIABILITY',TRUE),
    (p_store_id,'2120','Customer Refund Payables','CURRENT_LIABILITY',TRUE),
    (p_store_id,'2200','Supplier Advances','CURRENT_ASSET',TRUE),
    (p_store_id,'4000','Sales Revenue','REVENUE',TRUE),
    (p_store_id,'4010','Sales Returns','REVENUE',TRUE),
    (p_store_id,'4100','Inventory Adjustment Gain','REVENUE',TRUE),
    (p_store_id,'4200','Purchase Return Gain','REVENUE',TRUE),
    (p_store_id,'5000','Cost of Goods Sold','COST_OF_GOODS_SOLD',TRUE),
    (p_store_id,'5100','Inventory Adjustment Loss','EXPENSE',TRUE),
    (p_store_id,'5200','Purchase Return Loss','EXPENSE',TRUE)
  ON CONFLICT(store_id,account_code) DO NOTHING;
END;
$seed_coa_c42$;

SELECT public.seed_default_chart_of_accounts(id) FROM public.stores;

REVOKE ALL ON FUNCTION public.seed_default_chart_of_accounts(UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 8. Payment allocations: allow a replacement allocation after a full reversal;
--    reversed allocations do not consume the payment or the invoice capacity.
-- ---------------------------------------------------------------------------
DO $drop_alloc_unique$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid='public.payment_allocations'::regclass
                AND conname='payment_allocations_payment_id_invoice_id_key') THEN
    ALTER TABLE public.payment_allocations DROP CONSTRAINT payment_allocations_payment_id_invoice_id_key;
  END IF;
END
$drop_alloc_unique$;

CREATE OR REPLACE FUNCTION public.validate_payment_allocations()
RETURNS TRIGGER AS $$
DECLARE
    v_invoice_remaining NUMERIC(18,4);
    v_invoice_credit NUMERIC(18,4):=0;
    v_payment_amount NUMERIC(18,4);
    v_payment_allocated NUMERIC(18,4);
BEGIN
    PERFORM 1 FROM invoices WHERE id = NEW.invoice_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Invoice not found'; END IF;
    PERFORM 1 FROM customer_payments WHERE id = NEW.payment_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer payment not found'; END IF;

    SELECT remaining_amount INTO v_invoice_remaining FROM invoices WHERE id = NEW.invoice_id;
    SELECT amount INTO v_payment_amount FROM customer_payments WHERE id = NEW.payment_id;

    -- remaining_amount already nets out every active allocation. On UPDATE the
    -- old amount is added back so the row can be replaced without double count.
    IF TG_OP = 'UPDATE' AND NOT EXISTS (
         SELECT 1 FROM public.invoice_settlement_reversal_lines rl
          WHERE rl.allocation_id = OLD.id) THEN
      v_invoice_credit := OLD.allocated_amount;
    END IF;
    SELECT COALESCE(SUM(pa.allocated_amount), 0) INTO v_payment_allocated
      FROM payment_allocations pa
     WHERE pa.payment_id = NEW.payment_id
       AND pa.id IS DISTINCT FROM NEW.id
       AND NOT EXISTS (SELECT 1 FROM public.invoice_settlement_reversal_lines rl
                        WHERE rl.allocation_id = pa.id);

    IF NEW.allocated_amount > v_invoice_remaining + v_invoice_credit THEN
        RAISE EXCEPTION 'Allocation exceeds invoice remaining amount';
    END IF;
    IF v_payment_allocated + NEW.allocated_amount > v_payment_amount THEN
        RAISE EXCEPTION 'Total allocations exceed payment amount';
    END IF;
    RETURN NEW;
END
$$ LANGUAGE plpgsql SET search_path=pg_catalog,extensions,public,pg_temp;

-- Settlement-version bumps are performed inside the payment wrapper after the
-- pre-accounting RPC succeeds. A session GUC or trigger is not used because
-- custom GUCs are user-settable and could be forged by any authenticated user.
DROP TRIGGER IF EXISTS trg_payment_allocations_bump_settlement ON public.payment_allocations;
DROP FUNCTION IF EXISTS public._c4_2_bump_invoice_settlement_version();

-- RLS: correction tables are written only through SECURITY DEFINER RPCs.
ALTER TABLE public.invoice_correction_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_line_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_settlement_reversal_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_refund_obligations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.invoice_correction_documents, public.invoice_line_revisions,
  public.invoice_settlement_reversal_lines, public.invoice_refund_obligations
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.invoice_correction_documents, public.invoice_line_revisions,
  public.invoice_settlement_reversal_lines, public.invoice_refund_obligations
  TO authenticated;

-- Customer ledger ADJUSTMENT now maps to an invoice correction document.
CREATE OR REPLACE FUNCTION public.validate_ledger_reference_same_store()
RETURNS TRIGGER AS $$
DECLARE
  v_store UUID; v_related UUID; v_owner_store UUID;
  v_count INTEGER; v_store_count INTEGER;
BEGIN
  IF TG_TABLE_NAME='customer_ledgers' THEN
    IF NEW.reference_id IS NULL THEN
      IF NEW.type IN ('SALE','PAYMENT','RETURN') THEN
        RAISE EXCEPTION 'Customer ledger % entries require a source reference',NEW.type;
      END IF;
      RETURN NEW;
    END IF;
    CASE NEW.type
      WHEN 'SALE' THEN
        SELECT store_id,customer_id INTO v_store,v_related
          FROM public.invoices WHERE id=NEW.reference_id AND type='SALE' FOR SHARE;
      WHEN 'PAYMENT' THEN
        SELECT c.store_id,cp.customer_id INTO v_store,v_related
          FROM public.customer_payments cp JOIN public.customers c ON c.id=cp.customer_id
         WHERE cp.id=NEW.reference_id FOR SHARE OF cp,c;
      WHEN 'RETURN' THEN
        SELECT sr.store_id,i.customer_id INTO v_store,v_related
          FROM public.sales_returns sr JOIN public.invoices i ON i.id=sr.original_invoice_id
         WHERE sr.id=NEW.reference_id FOR SHARE OF sr,i;
      WHEN 'ADJUSTMENT' THEN
        SELECT d.store_id,i.customer_id INTO v_store,v_related
          FROM public.invoice_correction_documents d
          JOIN public.invoices i ON i.id=d.invoice_id
         WHERE d.id=NEW.reference_id FOR SHARE OF d,i;
        IF v_store IS NULL THEN
          RAISE EXCEPTION 'Customer ledger adjustment reference must be an invoice correction document';
        END IF;
      ELSE
        RAISE EXCEPTION 'Unsupported customer ledger type %',NEW.type;
    END CASE;
    SELECT store_id INTO v_owner_store FROM public.customers WHERE id=NEW.customer_id FOR SHARE;
    IF v_store IS NULL OR v_store IS DISTINCT FROM v_owner_store OR v_related IS DISTINCT FROM NEW.customer_id THEN
      RAISE EXCEPTION 'Customer ledger source must belong to the same customer and store';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME='supplier_ledger' THEN
    IF NEW.reference_id IS NULL THEN
      IF NEW.type IN ('PURCHASE','PAYMENT','RETURN','ADJUSTMENT') THEN
        RAISE EXCEPTION 'Supplier ledger % entries require a source reference',NEW.type;
      END IF;
      RETURN NEW;
    END IF;
    CASE NEW.type
      WHEN 'PURCHASE' THEN
        SELECT store_id,supplier_id INTO v_store,v_related
          FROM public.purchases WHERE id=NEW.reference_id FOR SHARE;
      WHEN 'PAYMENT' THEN
        SELECT s.store_id,sp.supplier_id INTO v_store,v_related
          FROM public.supplier_payments sp JOIN public.suppliers s ON s.id=sp.supplier_id
         WHERE sp.id=NEW.reference_id FOR SHARE OF sp,s;
      WHEN 'RETURN' THEN
        SELECT pr.store_id,p.supplier_id INTO v_store,v_related
          FROM public.purchase_returns pr JOIN public.purchases p ON p.id=pr.original_purchase_id
         WHERE pr.id=NEW.reference_id FOR SHARE OF pr,p;
      WHEN 'ADJUSTMENT' THEN
        PERFORM 1 FROM public.purchase_receipts WHERE id=NEW.reference_id FOR SHARE;
        PERFORM 1 FROM public.purchase_closures WHERE id=NEW.reference_id FOR SHARE;
        PERFORM 1 FROM public.purchase_amendments WHERE id=NEW.reference_id FOR SHARE;
        SELECT COUNT(*),COUNT(DISTINCT store_id) INTO v_count,v_store_count
          FROM (
            SELECT p.store_id,p.supplier_id FROM public.purchase_receipts pr
              JOIN public.purchases p ON p.id=pr.purchase_id WHERE pr.id=NEW.reference_id
            UNION ALL
            SELECT p.store_id,p.supplier_id FROM public.purchase_closures pc
              JOIN public.purchases p ON p.id=pc.purchase_id WHERE pc.id=NEW.reference_id
            UNION ALL
            SELECT p.store_id,p.supplier_id FROM public.purchase_amendments pa
              JOIN public.purchases p ON p.id=pa.purchase_id WHERE pa.id=NEW.reference_id
          ) AS adjustment_sources;
        IF v_count<>1 OR v_store_count<>1 THEN
          RAISE EXCEPTION 'Supplier ledger adjustment source must resolve to exactly one purchase extension record';
        END IF;
        SELECT store_id,supplier_id INTO v_store,v_related
          FROM (
            SELECT p.store_id,p.supplier_id FROM public.purchase_receipts pr
              JOIN public.purchases p ON p.id=pr.purchase_id WHERE pr.id=NEW.reference_id
            UNION ALL
            SELECT p.store_id,p.supplier_id FROM public.purchase_closures pc
              JOIN public.purchases p ON p.id=pc.purchase_id WHERE pc.id=NEW.reference_id
            UNION ALL
            SELECT p.store_id,p.supplier_id FROM public.purchase_amendments pa
              JOIN public.purchases p ON p.id=pa.purchase_id WHERE pa.id=NEW.reference_id
          ) AS adjustment_sources LIMIT 1;
      ELSE
        RAISE EXCEPTION 'Unsupported supplier ledger type %',NEW.type;
    END CASE;
    SELECT store_id INTO v_owner_store FROM public.suppliers WHERE id=NEW.supplier_id FOR SHARE;
    IF v_store IS NULL OR v_store IS DISTINCT FROM v_owner_store OR v_related IS DISTINCT FROM NEW.supplier_id THEN
      RAISE EXCEPTION 'Supplier ledger source must belong to the same supplier and store';
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'Unsupported ledger table %',TG_TABLE_NAME;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp;

COMMIT;
