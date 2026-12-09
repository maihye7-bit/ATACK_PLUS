-- Whole-database postcondition: no ordinary return may retain an incomplete allocation.
DO $sales_return_allocation_global_invariant$
DECLARE
  v_bad TEXT;
BEGIN
  IF to_regclass('public.sales_returns') IS NULL THEN
    RAISE NOTICE 'SKIP: sales_returns absent (migration chain incomplete)';
    RETURN;
  END IF;

  SELECT string_agg(
    format(
      '%s method=%s total=%s applied=%s credit=%s cash=%s',
      id,COALESCE(refund_method,'<NULL>'),total_amount,
      applied_to_debt,customer_credit_created,cash_refunded
    ),
    E'\n'
  )
  INTO v_bad
  FROM public.sales_returns
  WHERE refund_method IS DISTINCT FROM 'OWNER_SETTLEMENT'
    AND (
      applied_to_debt + customer_credit_created + cash_refunded
    ) IS DISTINCT FROM total_amount;

  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Incomplete sales return allocation persisted:%',E'\n'||v_bad;
  END IF;
END;
$sales_return_allocation_global_invariant$;
