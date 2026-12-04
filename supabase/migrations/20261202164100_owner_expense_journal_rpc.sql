BEGIN;

DO $expense_account_preflight$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM public.chart_of_accounts
     WHERE account_code='6000'
        AND (account_type IS DISTINCT FROM 'EXPENSE' OR is_active IS DISTINCT FROM TRUE)
  ) THEN
    RAISE EXCEPTION
       'Expense account migration blocked: account code 6000 is inactive or has a non-EXPENSE type';
  END IF;
END
$expense_account_preflight$;

INSERT INTO public.chart_of_accounts(
  store_id,account_code,account_name,account_type,is_active,sort_order
)
SELECT s.id,'6000','Operating Expenses (المصاريف التشغيلية)','EXPENSE',TRUE,6000
  FROM public.stores s
ON CONFLICT(store_id,account_code) DO NOTHING;

CREATE OR REPLACE FUNCTION public.ensure_operating_expense_account(p_store_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $ensure_operating_expense_account$
BEGIN
  IF p_store_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.stores WHERE id=p_store_id
  ) THEN
    RAISE EXCEPTION 'Cannot seed operating expense account for an unknown store';
  END IF;
  INSERT INTO public.chart_of_accounts(
    store_id,account_code,account_name,account_type,is_active,sort_order
  ) VALUES (
    p_store_id,'6000','Operating Expenses (المصاريف التشغيلية)','EXPENSE',TRUE,6000
  )
  ON CONFLICT(store_id,account_code) DO NOTHING;
END;
$ensure_operating_expense_account$;

CREATE OR REPLACE FUNCTION public.seed_operating_expense_account()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $seed_operating_expense_account$
BEGIN
  PERFORM public.ensure_operating_expense_account(NEW.id);
  RETURN NEW;
END;
$seed_operating_expense_account$;

REVOKE ALL ON FUNCTION public.ensure_operating_expense_account(UUID)
  FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.seed_operating_expense_account()
  FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER IF EXISTS trg_seed_operating_expense_account ON public.stores;
CREATE TRIGGER trg_seed_operating_expense_account
AFTER INSERT ON public.stores
FOR EACH ROW EXECUTE FUNCTION public.seed_operating_expense_account();

CREATE OR REPLACE FUNCTION public.resolve_cash_bank_payment_account(
  p_store_id UUID,
  p_account_id UUID
) RETURNS TABLE(account_code TEXT,payment_method TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,public,pg_temp
AS $resolve_cash_bank_payment_account$
DECLARE
  v_account_type TEXT;
  v_account_code TEXT;
  v_payment_method TEXT;
BEGIN
  SELECT coa.account_type,coa.account_code
    INTO v_account_type,v_account_code
    FROM public.chart_of_accounts coa
   WHERE coa.id=p_account_id AND coa.store_id=p_store_id AND coa.is_active
   FOR SHARE;
  IF v_account_type IS DISTINCT FROM 'CURRENT_ASSET' THEN
    RAISE EXCEPTION 'Selected payment account is not an active current asset in this store'
      USING ERRCODE='23514';
  END IF;

  WITH RECURSIVE account_chain(
    id,parent_id,account_code,account_type,is_active,path
  ) AS (
    SELECT coa.id,coa.parent_id,coa.account_code,coa.account_type,
           coa.is_active,ARRAY[coa.id]
      FROM public.chart_of_accounts coa
     WHERE coa.id=p_account_id AND coa.store_id=p_store_id
    UNION ALL
    SELECT parent.id,parent.parent_id,parent.account_code,parent.account_type,
           parent.is_active,child.path||parent.id
      FROM public.chart_of_accounts parent
      JOIN account_chain child ON parent.id=child.parent_id
     WHERE parent.store_id=p_store_id AND NOT parent.id=ANY(child.path)
  )
  SELECT CASE
    WHEN bool_or(chain.account_code='1000'
                 AND chain.account_type='CURRENT_ASSET'
                 AND chain.is_active)
      THEN 'CASH'
    WHEN bool_or(chain.account_code='1100'
                 AND chain.account_type='CURRENT_ASSET'
                 AND chain.is_active)
      THEN 'BANK_TRANSFER'
    ELSE NULL
  END INTO v_payment_method
    FROM account_chain chain;
  IF v_payment_method IS NULL THEN
    RAISE EXCEPTION 'Selected payment account must be a cash or bank account, or its subaccount'
      USING ERRCODE='23514';
  END IF;
  RETURN QUERY SELECT v_account_code,v_payment_method;
END;
$resolve_cash_bank_payment_account$;

REVOKE ALL ON FUNCTION public.resolve_cash_bank_payment_account(UUID,UUID)
  FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.process_expense(
  p_store_id UUID,
  p_operation_id UUID,
  p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $process_expense$
DECLARE
  v_user UUID;
  v_replay BOOLEAN;
  v_expense UUID:=NULLIF(p_payload->>'id','')::UUID;
  v_amount NUMERIC:=NULLIF(p_payload->>'amount','')::NUMERIC;
  v_category TEXT:=NULLIF(BTRIM(p_payload->>'category'),'');
  v_expense_account UUID:=NULLIF(p_payload->>'expense_account_id','')::UUID;
  v_payment_account UUID:=NULLIF(p_payload->>'payment_account_id','')::UUID;
  v_expense_account_code TEXT;
  v_payment_account_code TEXT;
  v_payment_method TEXT;
  v_expense_account_type TEXT;
  v_journal UUID;
BEGIN
  SELECT c.app_user_id,c.already_processed
    INTO v_user,v_replay
    FROM public._claim_business_operation(
      p_store_id,p_operation_id,'expense',v_expense,p_payload,'reports.financial'
    ) c;

  IF v_replay THEN
    SELECT id INTO v_journal
      FROM public.journal_entries
     WHERE store_id=p_store_id AND source_type='EXPENSE' AND source_id=v_expense;
    IF v_journal IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.expenses e
       WHERE e.id=v_expense AND e.store_id=p_store_id
    ) THEN
      RAISE EXCEPTION 'Expense replay has no persisted expense and journal';
    END IF;
    RETURN jsonb_build_object(
      'success',TRUE,'replayed',TRUE,'expense_id',v_expense,'journal_entry_id',v_journal
    );
  END IF;

  IF v_expense IS NULL OR v_amount IS NULL OR v_amount<=0 OR v_category IS NULL
     OR NULLIF(p_payload->>'expense_date','') IS NULL THEN
    RAISE EXCEPTION 'Expense ID, category, positive amount and expense date are required'
      USING ERRCODE='22023';
  END IF;
  IF v_amount<>trunc(v_amount,4) OR v_amount>=100000000000000 THEN
    RAISE EXCEPTION 'Expense amount exceeds the supported four-decimal precision'
      USING ERRCODE='22003';
  END IF;
  SELECT account_type INTO v_expense_account_type
    FROM public.chart_of_accounts
   WHERE id=v_expense_account AND store_id=p_store_id AND is_active
   FOR SHARE;
  IF v_expense_account_type IS DISTINCT FROM 'EXPENSE' THEN
    RAISE EXCEPTION 'Selected expense account is not an active expense account in this store'
      USING ERRCODE='23514';
  END IF;
  SELECT account_code INTO v_expense_account_code
    FROM public.chart_of_accounts
   WHERE id=v_expense_account AND store_id=p_store_id AND is_active
     AND account_type='EXPENSE'
   FOR SHARE;

  SELECT resolved.account_code,resolved.payment_method
    INTO v_payment_account_code,v_payment_method
    FROM public.resolve_cash_bank_payment_account(p_store_id,v_payment_account) resolved;

  INSERT INTO public.expenses(
    id,store_id,category,description,amount,expense_date,payment_method,
    receipt_number,created_by,is_synced,sync_status,synced_at
  ) VALUES (
    v_expense,p_store_id,v_category,NULLIF(BTRIM(p_payload->>'description'),''),
    v_amount,(p_payload->>'expense_date')::TIMESTAMPTZ,v_payment_method,
    NULLIF(BTRIM(p_payload->>'receipt_number'),''),v_user,TRUE,'SYNCED',NOW()
  );

  v_journal:=public._post_journal_entry(
    p_store_id,'EXPENSE',v_expense,
    COALESCE(NULLIF(BTRIM(p_payload->>'description'),''),v_category),
    v_user,
    jsonb_build_array(
      jsonb_build_object(
        'account_code',v_expense_account_code,'entry_type','DEBIT',
        'amount',v_amount,'description','Operating expense: '||v_category
      ),
      jsonb_build_object(
        'account_code',v_payment_account_code,'entry_type','CREDIT',
        'amount',v_amount,'description','Expense payment: '||v_payment_method
      )
    ),
    (p_payload->>'expense_date')::TIMESTAMPTZ
  );

  RETURN jsonb_build_object(
    'success',TRUE,'replayed',FALSE,'expense_id',v_expense,'journal_entry_id',v_journal
  );
END;
$process_expense$;

REVOKE ALL ON FUNCTION public.process_expense(UUID,UUID,JSONB)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.process_expense(UUID,UUID,JSONB)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.process_revenue(
  p_store_id UUID,
  p_operation_id UUID,
  p_payload JSONB
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,extensions,public,pg_temp
AS $process_revenue$
DECLARE
  v_user UUID;
  v_replay BOOLEAN;
  v_revenue UUID:=NULLIF(p_payload->>'id','')::UUID;
  v_amount NUMERIC:=NULLIF(p_payload->>'amount','')::NUMERIC;
  v_category TEXT:=NULLIF(BTRIM(p_payload->>'category'),'');
  v_revenue_account UUID:=NULLIF(p_payload->>'revenue_account_id','')::UUID;
  v_payment_account UUID:=NULLIF(p_payload->>'payment_account_id','')::UUID;
  v_revenue_account_code TEXT;
  v_payment_account_code TEXT;
  v_payment_method TEXT;
  v_revenue_account_type TEXT;
  v_journal UUID;
BEGIN
  SELECT c.app_user_id,c.already_processed
    INTO v_user,v_replay
    FROM public._claim_business_operation(
      p_store_id,p_operation_id,'revenue',v_revenue,p_payload,'reports.financial'
    ) c;

  IF v_replay THEN
    SELECT id INTO v_journal
      FROM public.journal_entries
     WHERE store_id=p_store_id AND source_type='REVENUE' AND source_id=v_revenue;
    IF v_journal IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.revenues r
       WHERE r.id=v_revenue AND r.store_id=p_store_id
    ) THEN
      RAISE EXCEPTION 'Revenue replay has no persisted revenue and journal';
    END IF;
    RETURN jsonb_build_object(
      'success',TRUE,'replayed',TRUE,'revenue_id',v_revenue,'journal_entry_id',v_journal
    );
  END IF;

  IF v_revenue IS NULL OR v_amount IS NULL OR v_amount<=0 OR v_category IS NULL
     OR NULLIF(p_payload->>'revenue_date','') IS NULL THEN
    RAISE EXCEPTION 'Revenue ID, category, positive amount and revenue date are required'
      USING ERRCODE='22023';
  END IF;
  IF v_amount<>trunc(v_amount,4) OR v_amount>=100000000000000 THEN
    RAISE EXCEPTION 'Revenue amount exceeds the supported four-decimal precision'
      USING ERRCODE='22003';
  END IF;

  SELECT account_type INTO v_revenue_account_type
    FROM public.chart_of_accounts
   WHERE id=v_revenue_account AND store_id=p_store_id AND is_active
   FOR SHARE;
  IF v_revenue_account_type IS NULL
     OR v_revenue_account_type NOT IN ('REVENUE','INCOME') THEN
    RAISE EXCEPTION 'Selected revenue account is not an active revenue/income account in this store'
      USING ERRCODE='23514';
  END IF;
  SELECT account_code INTO v_revenue_account_code
    FROM public.chart_of_accounts
   WHERE id=v_revenue_account AND store_id=p_store_id AND is_active
     AND account_type IN ('REVENUE','INCOME')
   FOR SHARE;

  SELECT resolved.account_code,resolved.payment_method
    INTO v_payment_account_code,v_payment_method
    FROM public.resolve_cash_bank_payment_account(p_store_id,v_payment_account) resolved;

  INSERT INTO public.revenues(
    id,store_id,category,description,amount,revenue_date,source,created_by,
    is_synced,sync_status,synced_at
  ) VALUES (
    v_revenue,p_store_id,v_category,NULLIF(BTRIM(p_payload->>'description'),''),
    v_amount,(p_payload->>'revenue_date')::TIMESTAMPTZ,
    NULLIF(BTRIM(p_payload->>'source'),''),v_user,TRUE,'SYNCED',NOW()
  );

  v_journal:=public._post_journal_entry(
    p_store_id,'REVENUE',v_revenue,
    COALESCE(NULLIF(BTRIM(p_payload->>'description'),''),v_category),
    v_user,
    jsonb_build_array(
      jsonb_build_object(
        'account_code',v_payment_account_code,'entry_type','DEBIT',
        'amount',v_amount,'description','Revenue receipt: '||v_category
      ),
      jsonb_build_object(
        'account_code',v_revenue_account_code,'entry_type','CREDIT',
        'amount',v_amount,'description','Revenue: '||v_category
      )
    ),
    (p_payload->>'revenue_date')::TIMESTAMPTZ
  );

  RETURN jsonb_build_object(
    'success',TRUE,'replayed',FALSE,'revenue_id',v_revenue,'journal_entry_id',v_journal
  );
END;
$process_revenue$;

REVOKE ALL ON FUNCTION public.process_revenue(UUID,UUID,JSONB)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.process_revenue(UUID,UUID,JSONB)
  TO authenticated;

COMMIT;
