-- Require the authenticated app device credential for sale and return writes.
BEGIN;

CREATE OR REPLACE FUNCTION public.process_sale_invoice(
    p_store_id UUID,
    p_operation_id UUID,
    p_payload JSONB,
    p_device_id UUID,
    p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $sale_with_device$
DECLARE
    v_result JSONB;
    v_previous_device_id TEXT;
    v_previous_device_token TEXT;
BEGIN
    PERFORM public.assert_sync_device_credential(
        p_store_id, p_device_id::TEXT, p_device_token
    );

    v_previous_device_id := current_setting('atack.business_device_id', TRUE);
    v_previous_device_token := current_setting('atack.business_device_token', TRUE);
    PERFORM set_config('atack.business_device_id', p_device_id::TEXT, TRUE);
    PERFORM set_config('atack.business_device_token', p_device_token, TRUE);

    v_result := public.process_sale_invoice(p_store_id, p_operation_id, p_payload);

    PERFORM set_config(
        'atack.business_device_id', COALESCE(v_previous_device_id, ''), TRUE
    );
    PERFORM set_config(
        'atack.business_device_token', COALESCE(v_previous_device_token, ''), TRUE
    );
    RETURN v_result;
END;
$sale_with_device$;

CREATE OR REPLACE FUNCTION public.process_sale_return(
    p_store_id UUID,
    p_operation_id UUID,
    p_payload JSONB,
    p_device_id UUID,
    p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $return_with_device$
BEGIN
    PERFORM public.assert_sync_device_credential(
        p_store_id, p_device_id::TEXT, p_device_token
    );

    RETURN public.process_sale_return(p_store_id, p_operation_id, p_payload);
END;
$return_with_device$;

REVOKE ALL ON FUNCTION public.process_sale_invoice(UUID, UUID, JSONB)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_sale_return(UUID, UUID, JSONB)
    FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.process_sale_invoice(UUID, UUID, JSONB, UUID, TEXT)
    FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.process_sale_return(UUID, UUID, JSONB, UUID, TEXT)
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.process_sale_invoice(UUID, UUID, JSONB, UUID, TEXT)
    TO authenticated;
GRANT EXECUTE ON FUNCTION public.process_sale_return(UUID, UUID, JSONB, UUID, TEXT)
    TO authenticated;

COMMIT;
