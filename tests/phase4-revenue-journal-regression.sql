-- Manual revenue uses the owner-selected active income and cash/bank accounts.
BEGIN;

SELECT set_config(
  'request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',TRUE
);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
INSERT INTO public.chart_of_accounts(
  id,store_id,account_code,account_name,account_type,parent_id,is_active
) VALUES (
  '99000000-0000-4000-8000-000000000094',
  '10000000-0000-4000-8000-000000000001','1002',
  'Revenue cash subaccount regression','CURRENT_ASSET',
  (SELECT id FROM public.chart_of_accounts
    WHERE store_id='10000000-0000-4000-8000-000000000001'
      AND account_code='1000'),TRUE
),(
  '99000000-0000-4000-8000-000000000096',
  '10000000-0000-4000-8000-000000000001','4099',
  'Inactive revenue regression','REVENUE',
  (SELECT id FROM public.chart_of_accounts
    WHERE store_id='10000000-0000-4000-8000-000000000001'
      AND account_code='4000'),FALSE
);
SET LOCAL ROLE authenticated;

DO $revenue_journal_regression$
DECLARE
  v_store UUID:='10000000-0000-4000-8000-000000000001';
  v_revenue UUID:='97000000-0000-4000-8000-000000000081';
  v_operation UUID:='98000000-0000-4000-8000-000000000081';
  v_income_account UUID;
  v_payload JSONB;
  v_first JSONB;
  v_replay JSONB;
  v_journal UUID;
  v_error TEXT;
  v_rejected BOOLEAN:=FALSE;
BEGIN
  IF NOT has_function_privilege(
    current_user,'public.process_revenue(uuid,uuid,jsonb)','EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Authenticated owner cannot execute process_revenue';
  END IF;
  SELECT id INTO v_income_account
    FROM public.chart_of_accounts
   WHERE store_id=v_store AND account_code='4000'
     AND account_type='REVENUE' AND is_active;
  IF v_income_account IS NULL THEN
    RAISE EXCEPTION 'Revenue regression fixture has no active revenue account';
  END IF;
  v_payload:=jsonb_build_object(
    'id',v_revenue,'category','Other income',
    'description','Revenue regression','amount','8.2500',
    'revenue_date','2026-12-04T10:00:00Z',
    'revenue_account_id',v_income_account,
    'payment_account_id','99000000-0000-4000-8000-000000000094',
    'source','Manual entry'
  );
  v_first:=public.process_revenue(v_store,v_operation,v_payload);
  v_replay:=public.process_revenue(v_store,v_operation,v_payload);
  IF COALESCE((v_first->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_first->>'replayed')::BOOLEAN,TRUE) IS NOT FALSE
     OR COALESCE((v_replay->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_replay->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Revenue create/replay response is invalid: %, %',v_first,v_replay;
  END IF;
  v_journal:=(v_first->>'journal_entry_id')::UUID;
  IF (SELECT count(*) FROM public.revenues
       WHERE id=v_revenue AND store_id=v_store)<>1
     OR (SELECT count(*) FROM public.journal_entries
          WHERE id=v_journal AND store_id=v_store
            AND source_type='REVENUE' AND source_id=v_revenue)<>1 THEN
    RAISE EXCEPTION 'Revenue replay created missing or duplicate source records';
  END IF;
  IF (SELECT count(*) FROM public.general_ledger WHERE journal_entry_id=v_journal)<>2
     OR (SELECT sum(amount) FROM public.general_ledger
          WHERE journal_entry_id=v_journal AND entry_type='DEBIT')<>8.2500
     OR (SELECT sum(amount) FROM public.general_ledger
          WHERE journal_entry_id=v_journal AND entry_type='CREDIT')<>8.2500
     OR NOT EXISTS (
       SELECT 1 FROM public.general_ledger gl
       JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='DEBIT'
          AND coa.account_code='1002'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.general_ledger gl
       JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='CREDIT'
          AND coa.id=v_income_account
     ) THEN
    RAISE EXCEPTION 'Revenue journal does not balance against the selected accounts';
  END IF;

  BEGIN
    PERFORM public.process_revenue(
      v_store,'98000000-0000-4000-8000-000000000082',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000082',
        'revenue_account_id','99000000-0000-4000-8000-000000000094'
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%active revenue/income account%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.revenues
     WHERE id='97000000-0000-4000-8000-000000000082'
  ) THEN
    RAISE EXCEPTION 'Revenue with a non-revenue account was not rejected atomically';
  END IF;
  v_rejected:=FALSE;

  BEGIN
    PERFORM public.process_revenue(
      v_store,'98000000-0000-4000-8000-000000000083',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000083',
        'revenue_account_id','99000000-0000-4000-8000-000000000096'
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%active revenue/income account%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.revenues
     WHERE id='97000000-0000-4000-8000-000000000083'
  ) THEN
    RAISE EXCEPTION 'Revenue with an inactive account was not rejected atomically';
  END IF;

  RAISE NOTICE 'PASS: selected revenue account, cash subaccount, balanced journal and idempotent replay';
END
$revenue_journal_regression$;

ROLLBACK;
