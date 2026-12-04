-- Authenticated expense posting must create one balanced, replay-safe journal.
BEGIN;

DO $expense_account_seed$
DECLARE
  v_new_store UUID:='10000000-0000-4000-8000-000000000091';
BEGIN
  INSERT INTO public.stores(id,name)
  VALUES(v_new_store,'Expense account seed regression')
  ON CONFLICT(id) DO NOTHING;
  IF (SELECT count(*) FROM public.chart_of_accounts
       WHERE store_id=v_new_store AND account_code='6000'
         AND account_type='EXPENSE')<>1 THEN
    RAISE EXCEPTION 'New store did not receive exactly one operating expense account';
  END IF;
  PERFORM public.ensure_operating_expense_account(v_new_store);
  PERFORM public.ensure_operating_expense_account(v_new_store);
  IF (SELECT count(*) FROM public.chart_of_accounts
       WHERE store_id=v_new_store AND account_code='6000'
         AND account_type='EXPENSE')<>1 THEN
    RAISE EXCEPTION 'Operating expense account seeding is not idempotent';
  END IF;
  UPDATE public.chart_of_accounts
     SET account_type='CURRENT_ASSET',is_active=TRUE
   WHERE store_id=v_new_store AND account_code='1000';
END
$expense_account_seed$;

INSERT INTO public.chart_of_accounts(
  id,store_id,account_code,account_name,account_type,parent_id,is_active
) VALUES
  ('99000000-0000-4000-8000-000000000091',
   '10000000-0000-4000-8000-000000000001','6099',
   'Expense subaccount regression','EXPENSE',
   (SELECT id FROM public.chart_of_accounts
     WHERE store_id='10000000-0000-4000-8000-000000000001'
       AND account_code='6000'),TRUE),
  ('99000000-0000-4000-8000-000000000092',
   '10000000-0000-4000-8000-000000000001','1001',
   'Cash drawer subaccount regression','CURRENT_ASSET',
   (SELECT id FROM public.chart_of_accounts
     WHERE store_id='10000000-0000-4000-8000-000000000001'
       AND account_code='1000'),TRUE),
  ('99000000-0000-4000-8000-000000000093',
   '10000000-0000-4000-8000-000000000001','6098',
   'Inactive expense regression','EXPENSE',
   (SELECT id FROM public.chart_of_accounts
     WHERE store_id='10000000-0000-4000-8000-000000000001'
       AND account_code='6000'),FALSE);

SELECT set_config(
  'test.other_store_payment',
  (SELECT id::TEXT FROM public.chart_of_accounts
    WHERE store_id='10000000-0000-4000-8000-000000000091'
      AND account_code='1000' AND is_active),
  TRUE
);
SELECT set_config(
  'test.other_store_expense',
  (SELECT id::TEXT FROM public.chart_of_accounts
    WHERE store_id='10000000-0000-4000-8000-000000000091'
      AND account_code='6000' AND is_active),
  TRUE
);
SELECT set_config('request.jwt.claim.sub',
  '20000000-0000-4000-8000-000000000001',TRUE);
SELECT set_config('request.jwt.claim.role','authenticated',TRUE);
SET LOCAL ROLE authenticated;

DO $expense_journal$
DECLARE
  v_store UUID:='10000000-0000-4000-8000-000000000001';
  v_expense UUID:='97000000-0000-4000-8000-000000000061';
  v_operation UUID:='98000000-0000-4000-8000-000000000061';
  v_payload JSONB;
  v_first JSONB;
  v_replay JSONB;
  v_journal UUID;
  v_other_store_payment UUID;
  v_other_store_expense UUID;
  v_error TEXT;
  v_rejected BOOLEAN:=FALSE;
BEGIN
  IF public.current_user_store_id() IS DISTINCT FROM v_store THEN
    RAISE EXCEPTION 'Expense RPC resolved the wrong store';
  END IF;
  IF NOT has_function_privilege(
    current_user,'public.process_expense(uuid,uuid,jsonb)','EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Authenticated owner cannot execute process_expense';
  END IF;
  IF (SELECT count(*) FROM public.chart_of_accounts
       WHERE store_id=v_store AND account_code='6000'
         AND account_type='EXPENSE' AND is_active)<>1 THEN
    RAISE EXCEPTION 'Expected exactly one active operating expense account';
  END IF;
  v_other_store_payment:=NULLIF(
    current_setting('test.other_store_payment',TRUE),''
  )::UUID;
  v_other_store_expense:=NULLIF(
    current_setting('test.other_store_expense',TRUE),''
  )::UUID;
  IF v_other_store_payment IS NULL OR v_other_store_expense IS NULL THEN
    RAISE EXCEPTION 'Expense regression cannot find the separate-store accounts';
  END IF;

  v_payload:=jsonb_build_object(
    'id',v_expense,'category','Utilities','description','Smoke test expense',
    'amount','12.3400','expense_date','2026-12-04T10:00:00Z',
    'expense_account_id','99000000-0000-4000-8000-000000000091',
    'payment_account_id','99000000-0000-4000-8000-000000000092',
    'receipt_number','EXP-REGRESSION'
  );
  v_first:=public.process_expense(v_store,v_operation,v_payload);
  v_replay:=public.process_expense(v_store,v_operation,v_payload);
  IF COALESCE((v_first->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_first->>'replayed')::BOOLEAN,TRUE) IS NOT FALSE
     OR COALESCE((v_replay->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_replay->>'replayed')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'Expense create/replay response is invalid: %, %',v_first,v_replay;
  END IF;
  v_journal:=(v_first->>'journal_entry_id')::UUID;
  IF (SELECT count(*) FROM public.expenses WHERE id=v_expense AND store_id=v_store)<>1
     OR (SELECT count(*) FROM public.journal_entries
          WHERE id=v_journal AND store_id=v_store
            AND source_type='EXPENSE' AND source_id=v_expense)<>1 THEN
    RAISE EXCEPTION 'Expense replay created missing or duplicate source records';
  END IF;
  IF (SELECT payment_method FROM public.expenses
       WHERE id=v_expense AND store_id=v_store) IS DISTINCT FROM 'CASH' THEN
    RAISE EXCEPTION 'Cash subaccount was not persisted with the correct payment method';
  END IF;
  IF (SELECT count(*) FROM public.general_ledger WHERE journal_entry_id=v_journal)<>2
     OR (SELECT sum(amount) FROM public.general_ledger
          WHERE journal_entry_id=v_journal AND entry_type='DEBIT')<>12.3400
     OR (SELECT sum(amount) FROM public.general_ledger
          WHERE journal_entry_id=v_journal AND entry_type='CREDIT')<>12.3400
     OR NOT EXISTS (
       SELECT 1 FROM public.general_ledger gl
       JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='DEBIT'
          AND coa.account_code='6099'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.general_ledger gl
       JOIN public.chart_of_accounts coa ON coa.id=gl.account_id
        WHERE gl.journal_entry_id=v_journal AND gl.entry_type='CREDIT'
          AND coa.account_code='1001'
     ) THEN
    RAISE EXCEPTION 'Expense journal does not balance against the selected accounts';
  END IF;

  BEGIN
    PERFORM public.process_expense(
      v_store,'98000000-0000-4000-8000-000000000063',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000063',
        'amount','1.00001'
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%supported four-decimal precision%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.expenses
     WHERE id='97000000-0000-4000-8000-000000000063'
  ) THEN
    RAISE EXCEPTION 'Expense with excess decimal precision was not rejected atomically';
  END IF;
  v_rejected:=FALSE;

  BEGIN
    PERFORM public.process_expense(
      v_store,'98000000-0000-4000-8000-000000000062',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000062',
        'payment_account_id','99000000-0000-4000-8000-000000000099'
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%active current asset in this store%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.expenses
     WHERE id='97000000-0000-4000-8000-000000000062'
  ) THEN
    RAISE EXCEPTION 'Expense with an invalid payment account was not rejected atomically';
  END IF;
  v_rejected:=FALSE;

  BEGIN
    PERFORM public.process_expense(
      v_store,'98000000-0000-4000-8000-000000000064',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000064',
        'expense_account_id','99000000-0000-4000-8000-000000000093'
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%active expense account in this store%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.expenses
     WHERE id='97000000-0000-4000-8000-000000000064'
  ) THEN
    RAISE EXCEPTION 'Expense with an inactive expense account was not rejected atomically';
  END IF;
  v_rejected:=FALSE;

  BEGIN
    PERFORM public.process_expense(
      v_store,'98000000-0000-4000-8000-000000000065',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000065',
        'payment_account_id',v_other_store_payment
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%active current asset in this store%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.expenses
     WHERE id='97000000-0000-4000-8000-000000000065'
  ) THEN
    RAISE EXCEPTION 'Cross-store payment account was not rejected atomically';
  END IF;
  v_rejected:=FALSE;

  BEGIN
    PERFORM public.process_expense(
      v_store,'98000000-0000-4000-8000-000000000066',
      v_payload||jsonb_build_object(
        'id','97000000-0000-4000-8000-000000000066',
        'expense_account_id',v_other_store_expense
      )
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
    IF v_error NOT LIKE '%active expense account in this store%' THEN
      RAISE;
    END IF;
    v_rejected:=TRUE;
  END;
  IF NOT v_rejected OR EXISTS (
    SELECT 1 FROM public.expenses
     WHERE id='97000000-0000-4000-8000-000000000066'
  ) THEN
    RAISE EXCEPTION 'Cross-store expense account was not rejected atomically';
  END IF;

  RAISE NOTICE 'PASS: owner expense posting, account validation, balanced journal and idempotent replay';
END
$expense_journal$;

ROLLBACK;
