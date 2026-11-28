-- Stage 3 / Parts D-E: offline D-021 inventory count evidence and stock ledger baseline.
-- Apply after SQLITE_MIGRATION_PHASE3_STOCK_TRANSFERS.sql.
-- The client must execute each count write/adjustment in BEGIN IMMEDIATE and
-- commit the stock row, movement, adjustment, count item and Change Log together.
BEGIN IMMEDIATE;

ALTER TABLE stock_movements ADD COLUMN ledger_sequence INTEGER NOT NULL DEFAULT 0;
UPDATE stock_movements
   SET ledger_sequence=(SELECT COUNT(*) FROM stock_movements m2 WHERE m2.rowid<=stock_movements.rowid);
CREATE UNIQUE INDEX uq_stock_movements_ledger_sequence ON stock_movements(ledger_sequence);

CREATE TABLE stock_ledger_baselines (
  store_id TEXT NOT NULL,
  product_id TEXT NOT NULL,
  location_id TEXT NOT NULL,
  opening_quantity NUMERIC NOT NULL,
  opening_reserved_quantity NUMERIC NOT NULL CHECK(opening_reserved_quantity>=0),
  opening_unit_cost NUMERIC NOT NULL CHECK(opening_unit_cost>=0),
  opening_value NUMERIC NOT NULL CHECK(opening_value>=0),
  baseline_sequence INTEGER NOT NULL,
  captured_at TEXT NOT NULL DEFAULT (datetime('now')),
  PRIMARY KEY(store_id,product_id,location_id),
  FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE RESTRICT,
  FOREIGN KEY(location_id,store_id) REFERENCES locations(id,store_id) ON DELETE RESTRICT
);
INSERT INTO stock_ledger_baselines(
 store_id,product_id,location_id,opening_quantity,opening_reserved_quantity,
 opening_unit_cost,opening_value,baseline_sequence
)
SELECT s.store_id,s.product_id,s.location_id,s.quantity,s.reserved_quantity,
       MAX(COALESCE(p.cost_price,0),0),
       ROUND(MAX(s.quantity,0)*MAX(COALESCE(p.cost_price,0),0),4),
       COALESCE((SELECT MAX(m.ledger_sequence) FROM stock_movements m WHERE m.store_id=s.store_id),0)
FROM stock s JOIN products p ON p.id=s.product_id AND p.store_id=s.store_id;

-- SQLite serializes writers. Assign every later movement a monotonic local sequence.
CREATE TRIGGER trg_stock_movements_ledger_sequence
AFTER INSERT ON stock_movements
WHEN NEW.ledger_sequence=0
BEGIN
  UPDATE stock_movements
     SET ledger_sequence=(SELECT COALESCE(MAX(ledger_sequence),0)+1
                            FROM stock_movements WHERE id<>NEW.id)
   WHERE id=NEW.id;
END;

CREATE TABLE stock_count_sessions (
  id TEXT PRIMARY KEY CHECK(length(id)=36),
  store_id TEXT NOT NULL CHECK(length(store_id)=36),
  location_id TEXT NOT NULL,
  count_number TEXT NOT NULL,
  count_mode TEXT NOT NULL CHECK(count_mode IN ('FULL','PARTIAL')),
  status TEXT NOT NULL DEFAULT 'COUNTING'
    CHECK(status IN ('COUNTING','SUBMITTED','APPROVED','CANCELLED')),
  reason TEXT,
  snapshot_at TEXT NOT NULL DEFAULT (datetime('now')),
  snapshot_sequence INTEGER NOT NULL,
  created_by TEXT NOT NULL CHECK(length(created_by)=36),
  device_id TEXT NOT NULL CHECK(length(device_id)=36),
  operation_id TEXT NOT NULL CHECK(length(operation_id)=36),
  submitted_by TEXT,
  approved_by TEXT,
  approved_at TEXT,
  approval_operation_id TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now')),
  UNIQUE(store_id,count_number),
  UNIQUE(store_id,operation_id),
  UNIQUE(id,store_id),
  FOREIGN KEY(store_id) REFERENCES stores(id) ON DELETE RESTRICT,
  FOREIGN KEY(location_id,store_id) REFERENCES locations(id,store_id) ON DELETE RESTRICT,
  FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE RESTRICT
);
CREATE INDEX idx_stock_count_sessions_status ON stock_count_sessions(store_id,status,created_at);

CREATE TABLE stock_count_items (
  id TEXT PRIMARY KEY CHECK(length(id)=36),
  session_id TEXT NOT NULL,
  store_id TEXT NOT NULL CHECK(length(store_id)=36),
  product_id TEXT NOT NULL CHECK(length(product_id)=36),
  unit_id TEXT NOT NULL,
  system_quantity NUMERIC NOT NULL,
  reserved_quantity NUMERIC NOT NULL CHECK(reserved_quantity>=0),
  counted_quantity NUMERIC,
  reason TEXT,
  counted_by TEXT,
  counted_at TEXT,
  approved_adjustment_id TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  CHECK(counted_quantity IS NULL OR counted_quantity>=reserved_quantity),
  UNIQUE(session_id,product_id),
  UNIQUE(id,store_id),
  FOREIGN KEY(session_id,store_id) REFERENCES stock_count_sessions(id,store_id) ON DELETE RESTRICT,
  FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE RESTRICT,
  FOREIGN KEY(unit_id) REFERENCES units(id) ON DELETE RESTRICT
);
CREATE INDEX idx_stock_count_items_session ON stock_count_items(store_id,session_id);

CREATE TABLE stock_count_events (
  id TEXT PRIMARY KEY CHECK(length(id)=36),
  session_id TEXT NOT NULL,
  store_id TEXT NOT NULL CHECK(length(store_id)=36),
  action TEXT NOT NULL CHECK(action IN ('CREATED','COUNT_RECORDED','SUBMITTED','APPROVED','CANCELLED')),
  operation_id TEXT NOT NULL CHECK(length(operation_id)=36),
  device_id TEXT NOT NULL CHECK(length(device_id)=36),
  created_by TEXT NOT NULL CHECK(length(created_by)=36),
  details_json TEXT NOT NULL DEFAULT '{}',
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  UNIQUE(store_id,operation_id),
  FOREIGN KEY(session_id,store_id) REFERENCES stock_count_sessions(id,store_id) ON DELETE RESTRICT,
  FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE RESTRICT
);
CREATE INDEX idx_stock_count_events_session ON stock_count_events(store_id,session_id,created_at);

-- Warehouse and product ownership is enforced for every offline count record.
CREATE TRIGGER trg_stock_ledger_baseline_scope_ins
BEFORE INSERT ON stock_ledger_baselines
WHEN NOT EXISTS(SELECT 1 FROM products p JOIN locations l
  ON l.id=NEW.location_id AND l.store_id=NEW.store_id
  WHERE p.id=NEW.product_id AND p.store_id=NEW.store_id)
BEGIN SELECT RAISE(ABORT,'Stock ledger baseline product/location must belong to the same store'); END;
CREATE TRIGGER trg_stock_count_session_scope_ins
BEFORE INSERT ON stock_count_sessions
WHEN NOT EXISTS(SELECT 1 FROM locations l WHERE l.id=NEW.location_id
  AND l.store_id=NEW.store_id AND l.is_active=1)
  OR NOT EXISTS(SELECT 1 FROM users u WHERE u.id=NEW.created_by AND u.store_id=NEW.store_id)
BEGIN SELECT RAISE(ABORT,'Inventory count warehouse/user must belong to the same store and be active'); END;

CREATE TRIGGER trg_stock_count_item_scope_ins
BEFORE INSERT ON stock_count_items
WHEN NOT EXISTS(SELECT 1 FROM products p JOIN stock_count_sessions s
  ON s.id=NEW.session_id AND s.store_id=NEW.store_id
  JOIN units u ON u.id=NEW.unit_id
  WHERE p.id=NEW.product_id AND p.store_id=NEW.store_id AND p.is_active=1
    AND s.status='COUNTING')
BEGIN SELECT RAISE(ABORT,'Inventory count item product/session/unit must belong to the same store'); END;

CREATE TRIGGER trg_stock_count_item_reason_ins
BEFORE INSERT ON stock_count_items
WHEN NEW.counted_quantity IS NOT NULL AND NEW.counted_quantity<>NEW.system_quantity
 AND (NEW.reason IS NULL OR length(trim(NEW.reason))=0)
BEGIN SELECT RAISE(ABORT,'Inventory count discrepancy requires a reason'); END;
CREATE TRIGGER trg_stock_count_item_reason_upd
BEFORE UPDATE OF counted_quantity,reason ON stock_count_items
WHEN NEW.counted_quantity IS NOT NULL AND NEW.counted_quantity<>NEW.system_quantity
 AND (NEW.reason IS NULL OR length(trim(NEW.reason))=0)
BEGIN SELECT RAISE(ABORT,'Inventory count discrepancy requires a reason'); END;

CREATE TRIGGER trg_stock_count_item_identity
BEFORE UPDATE OF id,session_id,store_id,product_id,unit_id,system_quantity,reserved_quantity ON stock_count_items
BEGIN SELECT RAISE(ABORT,'Inventory count item identity and snapshot are immutable'); END;

CREATE TRIGGER trg_stock_count_item_edit_state
BEFORE UPDATE ON stock_count_items
WHEN (SELECT status FROM stock_count_sessions WHERE id=OLD.session_id AND store_id=OLD.store_id)<>'COUNTING'
 AND NOT (
   (SELECT status FROM stock_count_sessions WHERE id=OLD.session_id AND store_id=OLD.store_id)='SUBMITTED'
   AND NEW.approved_adjustment_id IS NOT OLD.approved_adjustment_id
   AND NEW.id IS OLD.id AND NEW.session_id IS OLD.session_id AND NEW.store_id IS OLD.store_id
   AND NEW.product_id IS OLD.product_id AND NEW.unit_id IS OLD.unit_id
   AND NEW.system_quantity IS OLD.system_quantity AND NEW.reserved_quantity IS OLD.reserved_quantity
   AND NEW.counted_quantity IS OLD.counted_quantity AND NEW.reason IS OLD.reason
   AND NEW.counted_by IS OLD.counted_by AND NEW.counted_at IS OLD.counted_at
)
BEGIN SELECT RAISE(ABORT,'Submitted or approved inventory count items are immutable'); END;

CREATE TRIGGER trg_stock_ledger_baseline_immutable_update
BEFORE UPDATE ON stock_ledger_baselines
BEGIN SELECT RAISE(ABORT,'Stock ledger opening baseline is immutable'); END;
CREATE TRIGGER trg_stock_ledger_baseline_immutable_delete
BEFORE DELETE ON stock_ledger_baselines
BEGIN SELECT RAISE(ABORT,'Stock ledger opening baseline is immutable'); END;

CREATE TRIGGER trg_stock_count_session_identity
BEFORE UPDATE OF id,store_id,location_id,count_number,count_mode,reason,snapshot_at,
  snapshot_sequence,created_by,device_id,operation_id ON stock_count_sessions
BEGIN SELECT RAISE(ABORT,'Inventory count identity and snapshot are immutable'); END;
CREATE TRIGGER trg_stock_count_session_transition
BEFORE UPDATE OF status ON stock_count_sessions
WHEN NOT (
  (OLD.status='COUNTING' AND NEW.status IN ('SUBMITTED','CANCELLED'))
  OR (OLD.status='SUBMITTED' AND NEW.status IN ('APPROVED','CANCELLED'))
)
BEGIN SELECT RAISE(ABORT,'Invalid inventory count state transition'); END;

CREATE TRIGGER trg_stock_count_submit_guard
BEFORE UPDATE OF status ON stock_count_sessions
WHEN NEW.status='SUBMITTED' AND EXISTS(
 SELECT 1 FROM stock_count_items i WHERE i.session_id=OLD.id AND i.store_id=OLD.store_id
  AND (i.counted_quantity IS NULL OR
       (i.counted_quantity<>i.system_quantity AND (i.reason IS NULL OR length(trim(i.reason))=0)))
)
BEGIN SELECT RAISE(ABORT,'Every count item must be counted and every discrepancy must have a reason'); END;

CREATE TRIGGER trg_stock_count_approve_guard
BEFORE UPDATE OF status ON stock_count_sessions
WHEN NEW.status='APPROVED' AND (
  EXISTS(SELECT 1 FROM stock_count_items i
    WHERE i.session_id=OLD.id AND i.store_id=OLD.store_id
      AND (i.counted_quantity IS NULL OR
        (i.counted_quantity<>i.system_quantity AND
          (i.approved_adjustment_id IS NULL OR NOT EXISTS(
            SELECT 1 FROM stock_adjustments a JOIN stock_movements m
              ON m.reference_id=a.id AND m.reference_type='adjustment'
             WHERE a.id=i.approved_adjustment_id AND a.store_id=i.store_id
               AND a.product_id=i.product_id AND a.location_id=OLD.location_id
               AND m.store_id=a.store_id AND m.product_id=a.product_id
               AND a.quantity=ABS(i.counted_quantity-i.system_quantity)
               AND a.adjustment_type=CASE WHEN i.counted_quantity>i.system_quantity
                                         THEN 'INCREASE' ELSE 'DECREASE' END
               AND m.type='ADJUSTMENT' AND m.location_id=OLD.location_id
               AND m.quantity=a.quantity
          )))))
  OR EXISTS(SELECT 1 FROM stock_count_items i
    LEFT JOIN stock s ON s.product_id=i.product_id AND s.store_id=i.store_id AND s.location_id=OLD.location_id
    WHERE i.session_id=OLD.id AND i.store_id=OLD.store_id
      AND (COALESCE(s.quantity,0)<>i.counted_quantity
        OR COALESCE(s.reserved_quantity,0)<>i.reserved_quantity))
  OR EXISTS(SELECT 1 FROM stock_movements m
    WHERE m.store_id=OLD.store_id AND m.location_id=OLD.location_id
      AND m.ledger_sequence>OLD.snapshot_sequence
      AND EXISTS(SELECT 1 FROM stock_count_items i
        WHERE i.session_id=OLD.id AND i.store_id=OLD.store_id AND i.product_id=m.product_id)
      AND NOT EXISTS(SELECT 1 FROM stock_count_items i
        WHERE i.session_id=OLD.id AND i.store_id=OLD.store_id
          AND i.approved_adjustment_id=m.reference_id))
)
BEGIN SELECT RAISE(ABORT,'Count approval requires adjustments for every discrepancy and no intervening stock movement'); END;

CREATE TRIGGER trg_stock_count_session_immutable
BEFORE UPDATE ON stock_count_sessions
WHEN OLD.status IN ('APPROVED','CANCELLED')
BEGIN SELECT RAISE(ABORT,'Approved or cancelled inventory count is immutable'); END;
CREATE TRIGGER trg_stock_count_session_no_delete
BEFORE DELETE ON stock_count_sessions
BEGIN SELECT RAISE(ABORT,'Inventory count history cannot be deleted'); END;
CREATE TRIGGER trg_stock_count_item_no_delete
BEFORE DELETE ON stock_count_items
BEGIN SELECT RAISE(ABORT,'Inventory count history cannot be deleted'); END;
CREATE TRIGGER trg_stock_count_event_immutable_update
BEFORE UPDATE ON stock_count_events
BEGIN SELECT RAISE(ABORT,'Inventory count events are immutable'); END;
CREATE TRIGGER trg_stock_count_event_immutable_delete
BEFORE DELETE ON stock_count_events
BEGIN SELECT RAISE(ABORT,'Inventory count events are immutable'); END;

-- Change Log is part of the same local transaction as count state changes.
CREATE TRIGGER trg_stock_count_sessions_log_ins AFTER INSERT ON stock_count_sessions
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
  'stock_count_sessions',NEW.id,'INSERT',
  json_object('id',NEW.id,'store_id',NEW.store_id,'location_id',NEW.location_id,
    'count_number',NEW.count_number,'count_mode',NEW.count_mode,'status',NEW.status,
    'snapshot_sequence',NEW.snapshot_sequence,'created_by',NEW.created_by,'device_id',NEW.device_id));
END;
CREATE TRIGGER trg_stock_count_sessions_log_upd AFTER UPDATE ON stock_count_sessions
WHEN NEW.status IS NOT OLD.status
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,old_values_json,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
  'stock_count_sessions',NEW.id,'UPDATE',json_object('status',OLD.status),
  json_object('status',NEW.status,'submitted_by',NEW.submitted_by,'approved_by',NEW.approved_by,
    'approved_at',NEW.approved_at,'approval_operation_id',NEW.approval_operation_id));
END;
CREATE TRIGGER trg_stock_count_items_log_ins AFTER INSERT ON stock_count_items
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
  'stock_count_items',NEW.id,'INSERT',
  json_object('id',NEW.id,'store_id',NEW.store_id,'session_id',NEW.session_id,'product_id',NEW.product_id,
    'unit_id',NEW.unit_id,'system_quantity',NEW.system_quantity,'reserved_quantity',NEW.reserved_quantity));
END;
CREATE TRIGGER trg_stock_count_items_log_upd AFTER UPDATE ON stock_count_items
WHEN NEW.counted_quantity IS NOT OLD.counted_quantity OR NEW.approved_adjustment_id IS NOT OLD.approved_adjustment_id
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,old_values_json,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
  'stock_count_items',NEW.id,'UPDATE',
  json_object('counted_quantity',OLD.counted_quantity,'reason',OLD.reason),
  json_object('counted_quantity',NEW.counted_quantity,'reason',NEW.reason,
    'variance_quantity',NEW.counted_quantity-NEW.system_quantity,
    'approved_adjustment_id',NEW.approved_adjustment_id,'counted_by',NEW.counted_by,'counted_at',NEW.counted_at));
END;
CREATE TRIGGER trg_stock_count_events_log_ins AFTER INSERT ON stock_count_events
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
  'stock_count_events',NEW.id,'INSERT',
  json_object('id',NEW.id,'session_id',NEW.session_id,'action',NEW.action,
    'operation_id',NEW.operation_id,'device_id',NEW.device_id,'details_json',NEW.details_json));
END;

-- Read-only reconciliation view: opening baseline plus signed movements after it.
CREATE VIEW v_stock_ledger_reconciliation AS
WITH movement_totals AS (
 SELECT m.store_id,m.product_id,m.location_id,
  SUM(CASE
    WHEN m.type IN ('IN','RETURN_IN','TRANSFER_IN','TRANSFER_RETURN') THEN m.quantity
    WHEN m.type IN ('OUT','RETURN_OUT','TRANSFER_OUT') THEN -m.quantity
    WHEN m.type='ADJUSTMENT' AND a.adjustment_type='INCREASE' THEN m.quantity
    WHEN m.type='ADJUSTMENT' AND a.adjustment_type='DECREASE' THEN -m.quantity
    ELSE 0 END) AS quantity_delta,
  SUM(CASE
    WHEN m.type IN ('IN','RETURN_IN','TRANSFER_IN','TRANSFER_RETURN') THEN m.total_value
    WHEN m.type IN ('OUT','RETURN_OUT','TRANSFER_OUT') THEN -m.total_value
    WHEN m.type='ADJUSTMENT' AND a.adjustment_type='INCREASE' THEN m.total_value
    WHEN m.type='ADJUSTMENT' AND a.adjustment_type='DECREASE' THEN -m.total_value
    ELSE 0 END) AS value_delta,
  SUM(CASE WHEN m.type='ADJUSTMENT' AND a.id IS NULL THEN 1 ELSE 0 END) AS unclassified_adjustments
 FROM stock_movements m
 LEFT JOIN stock_adjustments a ON m.type='ADJUSTMENT'
   AND m.reference_type='adjustment' AND a.id=m.reference_id AND a.store_id=m.store_id
 WHERE m.ledger_sequence>(SELECT COALESCE(MAX(b.baseline_sequence),0)
   FROM stock_ledger_baselines b WHERE b.store_id=m.store_id)
 GROUP BY m.store_id,m.product_id,m.location_id
)
SELECT s.store_id,s.product_id,s.location_id,s.quantity AS actual_quantity,
       COALESCE(b.opening_quantity,0)+COALESCE(mt.quantity_delta,0) AS expected_quantity,
       COALESCE(b.opening_value,0)+COALESCE(mt.value_delta,0) AS ledger_value,
       COALESCE(mt.unclassified_adjustments,0) AS unclassified_adjustments,
       s.quantity-(COALESCE(b.opening_quantity,0)+COALESCE(mt.quantity_delta,0)) AS quantity_delta
FROM stock s
LEFT JOIN stock_ledger_baselines b
 ON b.store_id=s.store_id AND b.product_id=s.product_id AND b.location_id=s.location_id
LEFT JOIN movement_totals mt
 ON mt.store_id=s.store_id AND mt.product_id=s.product_id AND mt.location_id=s.location_id;

COMMIT;
