-- Stage 5 / R3: freeze each issued Pull page until its ACK is accepted.
-- Apply after D3.2 migrations 007-009 and Stage 4 device/cursor migration.
-- Existing pending pages must be drained before this additive migration is applied.
BEGIN;

DO $preflight$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.sync_delivery_pages
         WHERE acknowledged_at IS NULL
    ) THEN
        RAISE EXCEPTION
          'Cannot enable stable delivery snapshots while pending legacy pages exist; drain/resolve pending deliveries first';
    END IF;
END;
$preflight$;

ALTER TABLE public.sync_delivery_pages
    ADD COLUMN events_json JSONB NOT NULL DEFAULT '[]'::JSONB;
ALTER TABLE public.sync_delivery_pages
    ALTER COLUMN events_json DROP DEFAULT;

ALTER TABLE public.sync_delivery_pages
    ADD CONSTRAINT sync_delivery_events_json_array
    CHECK (
        jsonb_typeof(events_json) = 'array'
        AND (
            jsonb_array_length(events_json) = event_count
            OR (acknowledged_at IS NOT NULL AND jsonb_array_length(events_json) = 0)
        )
    );

CREATE UNIQUE INDEX uq_sync_delivery_one_pending
    ON public.sync_delivery_pages(
        store_id, device_id, table_name, cursor_after, credential_version
    )
    WHERE acknowledged_at IS NULL;

CREATE OR REPLACE FUNCTION public.get_unsynced_records_page(
    p_store_id UUID,
    p_device_id TEXT,
    p_table_name TEXT,
    p_device_token TEXT
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $pull_page$
DECLARE
    v_device_id UUID;
    v_user_id UUID;
    v_credential_version INTEGER;
    v_cursor_after BIGINT := 0;
    v_cursor_through BIGINT;
    v_raw_max BIGINT;
    v_page_max BIGINT;
    v_visible_count INTEGER := 0;
    v_event_count INTEGER := 0;
    v_has_more BOOLEAN := FALSE;
    v_events JSONB := '[]'::JSONB;
    v_page_hash TEXT;
    v_delivery_id UUID;
    v_pending_page public.sync_delivery_pages%ROWTYPE;
    v_allowed_tables CONSTANT TEXT[] := ARRAY[
        'stores','products','customers','suppliers','purchases','invoices',
        'sales_returns','customer_payments','supplier_payments','stock_movements',
        'categories','brands','product_units','stock','purchase_items',
        'customer_ledgers','payment_allocations','invoice_items','supplier_ledger',
        'return_items','expenses','revenues','purchase_returns','purchase_return_items',
        'stock_adjustments','inventory_batches','stock_alerts','chart_of_accounts',
        'journal_entries','general_ledger','purchase_receipts','purchase_receipt_items',
        'stock_transfers','stock_transfer_items','stock_transfer_events',
        'stock_count_sessions','stock_count_items','stock_count_events',
        'purchase_closures','purchase_closure_items','purchase_amendments','tombstones','locations'
    ];
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authenticated device session required';
    END IF;
    IF p_store_id IS NULL OR NULLIF(btrim(p_table_name), '') IS NULL
       OR NOT (p_table_name = ANY(v_allowed_tables)) THEN
        RAISE EXCEPTION 'Invalid store or table for Pull';
    END IF;

    PERFORM public.assert_sync_device_credential(p_store_id, p_device_id, p_device_token);
    v_device_id := p_device_id::UUID;

    SELECT u.id INTO v_user_id
      FROM public.users u
     WHERE u.auth_user_id = auth.uid()
       AND u.store_id = p_store_id
       AND u.is_active = TRUE
     LIMIT 1;

    SELECT dc.credential_version
      INTO v_credential_version
      FROM public.device_credentials dc
     WHERE dc.device_id = v_device_id
       AND dc.store_id = p_store_id
       AND dc.user_id = v_user_id
       AND dc.revoked_at IS NULL;

    IF v_credential_version IS NULL THEN
        RAISE EXCEPTION 'Device authentication failed';
    END IF;

    -- Serialize Pull/ACK for one device/table and keep lock order consistent:
    -- credential -> sync cursor -> delivery page.
    INSERT INTO public.sync_cursors(
        store_id, device_id, table_name, last_pull_seq, cursor_value
    ) VALUES (p_store_id, p_device_id, p_table_name, 0, '0')
    ON CONFLICT (store_id, device_id, table_name) DO NOTHING;

    SELECT sc.last_pull_seq
      INTO v_cursor_after
      FROM public.sync_cursors sc
     WHERE sc.store_id = p_store_id
       AND sc.device_id = p_device_id
       AND sc.table_name = p_table_name
     FOR UPDATE;

    -- A pending delivery is an immutable snapshot. Replays must return the exact
    -- same payload even if newer Change Log rows arrive before the ACK.
    SELECT dp.* INTO v_pending_page
      FROM public.sync_delivery_pages dp
     WHERE dp.store_id = p_store_id
       AND dp.device_id = v_device_id
       AND dp.table_name = p_table_name
       AND dp.cursor_after = v_cursor_after
       AND dp.credential_version = v_credential_version
       AND dp.acknowledged_at IS NULL
     FOR UPDATE;

    IF FOUND THEN
        UPDATE public.sync_delivery_pages
           SET last_issued_at = NOW()
         WHERE id = v_pending_page.id;
        RETURN jsonb_build_object(
            'delivery_id', v_pending_page.id,
            'table_name', v_pending_page.table_name,
            'event_count', v_pending_page.event_count,
            'has_more', v_pending_page.has_more,
            'page_hash', v_pending_page.page_hash,
            'events', v_pending_page.events_json
        );
    END IF;

    -- Select at most 501 visible rows. Hidden rows never affect has_more or the
    -- event count returned to the caller. If <=500 visible rows exist, the
    -- checkpoint advances over the raw hidden tail without exposing its size.
    WITH visible AS MATERIALIZED (
        SELECT cl.record_uuid,
               cl.operation,
               CASE WHEN cl.operation = 'DELETE' THEN cl.old_values_json ELSE cl.new_values_json END AS record_json,
               cl.sync_cursor,
               cl.created_at
          FROM public.change_log cl
         WHERE cl.store_id = p_store_id
           AND cl.table_name = p_table_name
           AND cl.sync_cursor > v_cursor_after
           AND public.can_read_sync_change(
               p_store_id,
               p_table_name,
               cl.operation,
               CASE WHEN cl.operation = 'DELETE' THEN cl.old_values_json ELSE cl.new_values_json END
           )
           -- Tombstone INSERT is the canonical delete signal. Tombstone metadata
           -- UPDATE/physical DELETE events are not part of the client delete contract.
           AND (p_table_name <> 'tombstones' OR cl.operation = 'INSERT')
         ORDER BY cl.sync_cursor ASC
         LIMIT 501
    ),
    page AS MATERIALIZED (
        SELECT * FROM visible
         ORDER BY sync_cursor ASC
         LIMIT 500
    )
    SELECT
        (SELECT COUNT(*)::INTEGER FROM visible),
        COALESCE((
            SELECT jsonb_agg(
                jsonb_build_object(
                    'event_type', CASE
                        WHEN p_table_name = 'tombstones' AND p.operation = 'INSERT' THEN 'DELETE'
                        ELSE p.operation
                    END,
                    'table_name', CASE
                        WHEN p_table_name = 'tombstones' AND p.operation = 'INSERT'
                            THEN p.record_json->>'table_name'
                        ELSE p_table_name
                    END,
                    'record_uuid', CASE
                        WHEN p_table_name = 'tombstones' AND p.operation = 'INSERT'
                            THEN (p.record_json->>'record_uuid')::UUID
                        ELSE p.record_uuid
                    END,
                    'operation', CASE
                        WHEN p_table_name = 'tombstones' AND p.operation = 'INSERT' THEN 'DELETE'
                        ELSE p.operation
                    END,
                    'tombstone_id', CASE
                        WHEN p_table_name = 'tombstones' AND p.operation = 'INSERT' THEN p.record_uuid
                        ELSE NULL
                    END,
                    'record_json', CASE
                        WHEN p_table_name = 'tombstones' AND p.operation = 'INSERT' THEN
                            jsonb_build_object(
                                'event_type', 'DELETE',
                                'store_id', p.record_json->'store_id',
                                'table_name', p.record_json->'table_name',
                                'record_uuid', p.record_json->'record_uuid',
                                'tombstone_id', p.record_uuid,
                                'deleted_at', p.record_json->'deleted_at',
                                'deleted_by', p.record_json->'deleted_by'
                            )
                        ELSE p.record_json
                    END,
                    'sync_cursor', p.sync_cursor,
                    'changed_at', p.created_at
                ) ORDER BY p.sync_cursor
            ) FROM page p
        ), '[]'::JSONB),
        (SELECT MAX(p.sync_cursor) FROM page p),
        (
            SELECT COALESCE(MAX(cl.sync_cursor), v_cursor_after)
              FROM public.change_log cl
             WHERE cl.store_id = p_store_id
               AND cl.table_name = p_table_name
               AND cl.sync_cursor > v_cursor_after
        )
      INTO v_visible_count, v_events, v_page_max, v_raw_max;

    v_has_more := v_visible_count > 500;
    v_event_count := LEAST(v_visible_count, 500);
    v_cursor_through := CASE
        WHEN v_has_more THEN v_page_max
        ELSE v_raw_max
    END;

    -- No visible events: safely checkpoint the invisible range server-side.
    -- The response is indistinguishable from an empty stream; no hidden count,
    -- cursor or record identity is disclosed and no ACK is required.
    IF v_event_count = 0 THEN
        IF v_cursor_through > v_cursor_after THEN
            INSERT INTO public.sync_cursors(
                store_id, device_id, table_name, last_pull_seq, cursor_value
            ) VALUES (
                p_store_id, p_device_id, p_table_name,
                v_cursor_through, v_cursor_through::TEXT
            )
            ON CONFLICT (store_id, device_id, table_name)
            DO UPDATE SET
                last_pull_seq = GREATEST(sync_cursors.last_pull_seq, EXCLUDED.last_pull_seq),
                cursor_value = GREATEST(sync_cursors.last_pull_seq, EXCLUDED.last_pull_seq)::TEXT,
                updated_at = NOW();
        END IF;

        RETURN jsonb_build_object(
            'delivery_id', NULL,
            'table_name', p_table_name,
            'event_count', 0,
            'has_more', FALSE,
            'events', '[]'::JSONB
        );
    END IF;

    v_page_hash := encode(
        public.atack_digest(
            convert_to(jsonb_build_object(
                'store_id', p_store_id,
                'device_id', v_device_id,
                'table_name', p_table_name,
                'cursor_after', v_cursor_after,
                'cursor_through', v_cursor_through,
                'credential_version', v_credential_version,
                'event_count', v_event_count,
                'has_more', v_has_more,
                'events', v_events
            )::TEXT, 'UTF8'),
            'sha256'
        ),
        'hex'
    );

    INSERT INTO public.sync_delivery_pages(
        store_id, device_id, table_name, cursor_after, cursor_through,
        event_count, has_more, page_hash, credential_version, events_json
    ) VALUES (
        p_store_id, v_device_id, p_table_name, v_cursor_after, v_cursor_through,
        v_event_count, v_has_more, v_page_hash, v_credential_version, v_events
    )
    ON CONFLICT ON CONSTRAINT uq_sync_delivery_page
    DO UPDATE SET last_issued_at = NOW()
    RETURNING id INTO v_delivery_id;

    RETURN jsonb_build_object(
        'delivery_id', v_delivery_id,
        'table_name', p_table_name,
        'event_count', v_event_count,
        'has_more', v_has_more,
        'page_hash', v_page_hash,
        'events', v_events
    );
END;
$pull_page$;

COMMIT;
