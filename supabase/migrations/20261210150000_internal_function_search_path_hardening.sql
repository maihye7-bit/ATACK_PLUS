-- Pin the execution path of the nine internal SECURITY INVOKER functions
-- identified by the managed-Staging search_path linter review.
-- Function bodies, ownership, ACLs, trigger bindings and invoker semantics remain unchanged.
BEGIN;

ALTER FUNCTION public.check_and_mark_processed(uuid,uuid,text,text,uuid,text)
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.check_idempotency_and_process(uuid,uuid,text,text,uuid,jsonb)
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.log_change(uuid,text,uuid,text,jsonb,jsonb)
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.process_outbox_entry(uuid,text,text)
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.trg_stock_last_updated_fn()
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.update_updated_at_column()
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.validate_payment_allocations()
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.validate_purchase_return_same_store()
  SET search_path = pg_catalog, extensions, public, pg_temp;
ALTER FUNCTION public.validate_supplier_payment_allocations()
  SET search_path = pg_catalog, extensions, public, pg_temp;

COMMIT;
