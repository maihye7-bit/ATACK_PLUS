-- Existing SQLite database upgrade for the Stage 3 inter-warehouse transfer model.
-- Apply after SQLITE_MIGRATION_PHASE3_WAREHOUSES.sql and
-- SQLITE_MIGRATION_PHASE3_NEGATIVE_STOCK.sql.
-- Offline application code must perform each operation in BEGIN IMMEDIATE and
-- write stock, movement, transfer item, event and change_log atomically.
PRAGMA foreign_keys=OFF;
BEGIN IMMEDIATE;

-- Expand the stock movement vocabulary while preserving D-016 evidence and all rows.
DROP TRIGGER IF EXISTS trg_stock_negative_authorization_ins;
DROP TRIGGER IF EXISTS trg_stock_negative_authorization_upd;
DROP TRIGGER IF EXISTS trg_stock_movements_negative_evidence_ins;
DROP TRIGGER IF EXISTS trg_stock_movements_negative_evidence_upd;
DROP TRIGGER IF EXISTS trg_stock_movements_store_location_ins;
DROP TRIGGER IF EXISTS trg_stock_movements_store_location_upd;
DROP TRIGGER IF EXISTS trg_stock_movements_log_change;
DROP TRIGGER IF EXISTS trg_stock_movements_log_change_upd;
DROP TRIGGER IF EXISTS trg_stock_movements_log_change_del;

CREATE TABLE stock_movements_new (
  id TEXT PRIMARY KEY CHECK(length(id)=36),
  product_id TEXT NOT NULL CHECK(length(product_id)=36),
  store_id TEXT NOT NULL CHECK(length(store_id)=36),
  location_id TEXT NOT NULL,
  type TEXT NOT NULL CHECK(type IN ('IN','OUT','ADJUSTMENT','RETURN_IN','RETURN_OUT','TRANSFER_OUT','TRANSFER_IN','TRANSFER_RETURN')),
  quantity NUMERIC(18,4) NOT NULL CHECK(quantity>0),
  unit_id TEXT NOT NULL CHECK(unit_id IN ('pcs','g','kg','liter','box','carton')),
  cost_per_unit NUMERIC(18,4) NOT NULL CHECK(cost_per_unit>=0),
  total_value NUMERIC(18,4) NOT NULL CHECK(total_value>=0),
  reference_id TEXT CHECK(reference_id IS NULL OR length(reference_id)=36),
  reference_type TEXT CHECK(reference_type IS NULL OR reference_type IN ('invoice','purchase','adjustment','return','transfer')),
  batch_number TEXT,
  expiry_date TEXT,
  reason TEXT,
  user_id TEXT NOT NULL CHECK(length(user_id)=36),
  operation_id TEXT,
  device_id TEXT,
  shortage_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(shortage_quantity>=0),
  negative_stock_authorized INTEGER NOT NULL DEFAULT 0 CHECK(negative_stock_authorized IN (0,1)),
  sync_status TEXT DEFAULT 'PENDING' CHECK(sync_status IN ('SYNCED','PENDING','ERROR','CONFLICT')),
  synced_at TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  CHECK((negative_stock_authorized=0 AND shortage_quantity=0)
     OR (negative_stock_authorized=1 AND shortage_quantity>0
         AND operation_id IS NOT NULL AND device_id IS NOT NULL AND length(trim(reason))>0)),
  CHECK((type NOT IN ('TRANSFER_OUT','TRANSFER_IN','TRANSFER_RETURN'))
     OR (reference_type='transfer' AND reference_id IS NOT NULL))
);
INSERT INTO stock_movements_new(
 id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
 reference_id,reference_type,batch_number,expiry_date,reason,user_id,operation_id,device_id,
 shortage_quantity,negative_stock_authorized,sync_status,synced_at,created_at
)
SELECT id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
 reference_id,reference_type,batch_number,expiry_date,reason,user_id,operation_id,device_id,
 shortage_quantity,negative_stock_authorized,sync_status,synced_at,created_at
FROM stock_movements;
DROP TABLE stock_movements;
ALTER TABLE stock_movements_new RENAME TO stock_movements;
CREATE INDEX idx_stock_movements_product ON stock_movements(product_id);
CREATE INDEX idx_stock_movements_date ON stock_movements(created_at);
CREATE INDEX idx_stock_movements_reference ON stock_movements(reference_type,reference_id);
CREATE INDEX idx_stock_movements_sync ON stock_movements(sync_status);

-- Recreate stock balance guards after the movement table has been rebuilt.
CREATE TRIGGER trg_stock_negative_authorization_ins
BEFORE INSERT ON stock
WHEN NEW.quantity<0 AND NOT EXISTS (
 SELECT 1 FROM stock_movements m
 WHERE m.store_id=NEW.store_id AND m.product_id=NEW.product_id
   AND m.location_id=NEW.location_id AND m.operation_id=NEW.last_operation_id
   AND m.negative_stock_authorized=1 AND m.shortage_quantity>0
   AND m.device_id IS NOT NULL AND length(trim(m.reason))>0
)
BEGIN SELECT RAISE(ABORT,'Negative stock requires an authorized movement in the same transaction'); END;
CREATE TRIGGER trg_stock_negative_authorization_upd
BEFORE UPDATE OF quantity,last_operation_id ON stock
WHEN NEW.quantity<0 AND NOT EXISTS (
 SELECT 1 FROM stock_movements m
 WHERE m.store_id=NEW.store_id AND m.product_id=NEW.product_id
   AND m.location_id=NEW.location_id AND m.operation_id=NEW.last_operation_id
   AND m.negative_stock_authorized=1 AND m.shortage_quantity>0
   AND m.device_id IS NOT NULL AND length(trim(m.reason))>0
)
BEGIN SELECT RAISE(ABORT,'Negative stock requires an authorized movement in the same transaction'); END;

CREATE TRIGGER trg_stock_movements_negative_evidence_ins
BEFORE INSERT ON stock_movements
WHEN NEW.negative_stock_authorized=1 AND
 (NEW.shortage_quantity<=0 OR NEW.operation_id IS NULL OR NEW.device_id IS NULL
  OR NEW.reason IS NULL OR length(trim(NEW.reason))=0)
BEGIN SELECT RAISE(ABORT,'Negative stock movement requires operation, device, shortage and reason'); END;
CREATE TRIGGER trg_stock_movements_negative_evidence_upd
BEFORE UPDATE OF negative_stock_authorized,shortage_quantity,operation_id,device_id,reason ON stock_movements
WHEN NEW.negative_stock_authorized=1 AND
 (NEW.shortage_quantity<=0 OR NEW.operation_id IS NULL OR NEW.device_id IS NULL
  OR NEW.reason IS NULL OR length(trim(NEW.reason))=0)
BEGIN SELECT RAISE(ABORT,'Negative stock movement requires operation, device, shortage and reason'); END;
CREATE TRIGGER trg_stock_movements_store_location_ins
BEFORE INSERT ON stock_movements
WHEN NOT EXISTS (
 SELECT 1 FROM products p JOIN locations l ON l.id=NEW.location_id AND l.store_id=NEW.store_id AND l.is_active=1
 JOIN users u ON u.id=NEW.user_id AND u.store_id=NEW.store_id
 WHERE p.id=NEW.product_id AND p.store_id=NEW.store_id
)
BEGIN SELECT RAISE(ABORT,'Stock movement product/location/user must belong to the same store'); END;
CREATE TRIGGER trg_stock_movements_store_location_upd
BEFORE UPDATE OF product_id,store_id,location_id,user_id ON stock_movements
WHEN NOT EXISTS (
 SELECT 1 FROM products p JOIN locations l ON l.id=NEW.location_id AND l.store_id=NEW.store_id AND l.is_active=1
 JOIN users u ON u.id=NEW.user_id AND u.store_id=NEW.store_id
 WHERE p.id=NEW.product_id AND p.store_id=NEW.store_id
)
BEGIN SELECT RAISE(ABORT,'Stock movement product/location/user must belong to the same store'); END;
CREATE TRIGGER trg_stock_movements_log_change AFTER INSERT ON stock_movements
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_movements',NEW.id,'INSERT',
 json_object('id',NEW.id,'store_id',NEW.store_id,'product_id',NEW.product_id,'location_id',NEW.location_id,
 'type',NEW.type,'quantity',NEW.quantity,'unit_id',NEW.unit_id,'cost_per_unit',NEW.cost_per_unit,
 'total_value',NEW.total_value,'reference_id',NEW.reference_id,'reference_type',NEW.reference_type,
 'reason',NEW.reason,'user_id',NEW.user_id,'operation_id',NEW.operation_id,'device_id',NEW.device_id,
 'shortage_quantity',NEW.shortage_quantity,'negative_stock_authorized',NEW.negative_stock_authorized,
 'created_at',NEW.created_at));
END;
CREATE TRIGGER trg_stock_movements_log_change_upd AFTER UPDATE ON stock_movements
WHEN NEW.type IS NOT OLD.type OR NEW.quantity IS NOT OLD.quantity OR NEW.location_id IS NOT OLD.location_id
 OR NEW.reference_id IS NOT OLD.reference_id OR NEW.reference_type IS NOT OLD.reference_type
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,old_values_json,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_movements',NEW.id,'UPDATE',
 json_object('id',OLD.id,'type',OLD.type,'quantity',OLD.quantity,'location_id',OLD.location_id),
 json_object('id',NEW.id,'type',NEW.type,'quantity',NEW.quantity,'location_id',NEW.location_id,
 'reference_id',NEW.reference_id,'reference_type',NEW.reference_type));
END;
CREATE TRIGGER trg_stock_movements_log_change_del AFTER DELETE ON stock_movements
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,old_values_json)
 VALUES(OLD.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=OLD.store_id),
 'stock_movements',OLD.id,'DELETE',json_object('id',OLD.id,'type',OLD.type,'quantity',OLD.quantity,
 'location_id',OLD.location_id,'reference_id',OLD.reference_id,'reference_type',OLD.reference_type));
END;

CREATE TABLE stock_transfers (
 id TEXT PRIMARY KEY CHECK(length(id)=36),
 store_id TEXT NOT NULL CHECK(length(store_id)=36),
 transfer_number TEXT NOT NULL,
 source_location_id TEXT NOT NULL,
 destination_location_id TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'DRAFT'
  CHECK(status IN ('DRAFT','IN_TRANSIT','PARTIALLY_RECEIVED','RECEIVED','CANCELLED')),
 reason TEXT NOT NULL CHECK(length(trim(reason))>0),
 created_by TEXT NOT NULL CHECK(length(created_by)=36),
 sent_by TEXT,
 completed_by TEXT,
 device_id TEXT,
 operation_id TEXT NOT NULL CHECK(length(operation_id)=36),
 sent_at TEXT,
 completed_at TEXT,
 cancelled_at TEXT,
 created_at TEXT NOT NULL DEFAULT (datetime('now')),
 updated_at TEXT NOT NULL DEFAULT (datetime('now')),
 CHECK(source_location_id<>destination_location_id),
 UNIQUE(store_id,transfer_number),
 UNIQUE(store_id,operation_id),
 UNIQUE(id,store_id),
 FOREIGN KEY(store_id) REFERENCES stores(id) ON DELETE RESTRICT,
 FOREIGN KEY(source_location_id,store_id) REFERENCES locations(id,store_id) ON DELETE RESTRICT,
 FOREIGN KEY(destination_location_id,store_id) REFERENCES locations(id,store_id) ON DELETE RESTRICT,
 FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE RESTRICT
);
CREATE INDEX idx_stock_transfers_store_status ON stock_transfers(store_id,status,created_at);
CREATE INDEX idx_stock_transfers_source ON stock_transfers(store_id,source_location_id,status);
CREATE INDEX idx_stock_transfers_destination ON stock_transfers(store_id,destination_location_id,status);

CREATE TABLE stock_transfer_items (
 id TEXT PRIMARY KEY CHECK(length(id)=36),
 transfer_id TEXT NOT NULL,
 store_id TEXT NOT NULL CHECK(length(store_id)=36),
 product_id TEXT NOT NULL CHECK(length(product_id)=36),
 unit_id TEXT NOT NULL,
 quantity NUMERIC(18,4) NOT NULL CHECK(quantity>0),
 sent_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(sent_quantity>=0),
 received_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(received_quantity>=0),
 cancelled_quantity NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(cancelled_quantity>=0),
 cost_per_unit NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(cost_per_unit>=0),
 total_value NUMERIC(18,4) NOT NULL DEFAULT 0 CHECK(total_value>=0),
 created_by TEXT NOT NULL CHECK(length(created_by)=36),
 created_at TEXT NOT NULL DEFAULT (datetime('now')),
 CHECK(sent_quantity<=quantity AND received_quantity<=sent_quantity
   AND cancelled_quantity<=sent_quantity-received_quantity),
 UNIQUE(transfer_id,product_id),
 UNIQUE(id,store_id),
 FOREIGN KEY(transfer_id,store_id) REFERENCES stock_transfers(id,store_id) ON DELETE RESTRICT,
 FOREIGN KEY(product_id,store_id) REFERENCES products(id,store_id) ON DELETE RESTRICT,
 FOREIGN KEY(unit_id) REFERENCES units(id) ON DELETE RESTRICT,
 FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE RESTRICT
);
CREATE INDEX idx_stock_transfer_items_transfer ON stock_transfer_items(store_id,transfer_id);

CREATE TABLE stock_transfer_events (
 id TEXT PRIMARY KEY CHECK(length(id)=36),
 transfer_id TEXT NOT NULL,
 store_id TEXT NOT NULL CHECK(length(store_id)=36),
 action TEXT NOT NULL CHECK(action IN ('CREATED','SENT','RECEIVED','CANCELLED')),
 operation_id TEXT NOT NULL CHECK(length(operation_id)=36),
 device_id TEXT NOT NULL CHECK(length(device_id)=36),
 created_by TEXT NOT NULL CHECK(length(created_by)=36),
 details_json TEXT NOT NULL DEFAULT '{}',
 created_at TEXT NOT NULL DEFAULT (datetime('now')),
 UNIQUE(store_id,operation_id),
 FOREIGN KEY(transfer_id,store_id) REFERENCES stock_transfers(id,store_id) ON DELETE RESTRICT,
 FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE RESTRICT
);
CREATE INDEX idx_stock_transfer_events_transfer ON stock_transfer_events(store_id,transfer_id,created_at);

-- Enforce same-store active warehouses and immutable audit history locally.
CREATE TRIGGER trg_stock_transfers_store_ins BEFORE INSERT ON stock_transfers
WHEN NOT EXISTS(SELECT 1 FROM locations s JOIN locations d
 WHERE s.id=NEW.source_location_id AND s.store_id=NEW.store_id AND s.is_active=1
 AND d.id=NEW.destination_location_id AND d.store_id=NEW.store_id AND d.is_active=1)
BEGIN SELECT RAISE(ABORT,'Transfer warehouses must be active and belong to the same store'); END;
CREATE TRIGGER trg_stock_transfers_store_upd BEFORE UPDATE OF store_id,source_location_id,destination_location_id ON stock_transfers
WHEN NOT EXISTS(SELECT 1 FROM locations s JOIN locations d
 WHERE s.id=NEW.source_location_id AND s.store_id=NEW.store_id AND s.is_active=1
 AND d.id=NEW.destination_location_id AND d.store_id=NEW.store_id AND d.is_active=1)
BEGIN SELECT RAISE(ABORT,'Transfer warehouses must be active and belong to the same store'); END;
CREATE TRIGGER trg_stock_transfer_items_store_ins BEFORE INSERT ON stock_transfer_items
WHEN NOT EXISTS(SELECT 1 FROM products p JOIN stock_transfers t
 ON t.id=NEW.transfer_id AND t.store_id=NEW.store_id
 WHERE p.id=NEW.product_id AND p.store_id=NEW.store_id)
BEGIN SELECT RAISE(ABORT,'Transfer product and header must belong to the same store'); END;
CREATE TRIGGER trg_stock_transfers_owner_ins BEFORE INSERT ON stock_transfers
WHEN NOT EXISTS(SELECT 1 FROM users u WHERE u.id=NEW.created_by AND u.store_id=NEW.store_id)
BEGIN SELECT RAISE(ABORT,'Transfer creator must belong to the transfer store'); END;
CREATE TRIGGER trg_stock_transfers_status_upd BEFORE UPDATE OF status ON stock_transfers
WHEN NOT (
 (OLD.status='DRAFT' AND NEW.status IN ('IN_TRANSIT','CANCELLED'))
 OR (OLD.status='IN_TRANSIT' AND NEW.status IN ('PARTIALLY_RECEIVED','RECEIVED','CANCELLED'))
 OR (OLD.status='PARTIALLY_RECEIVED' AND NEW.status IN ('PARTIALLY_RECEIVED','RECEIVED','CANCELLED'))
 OR OLD.status=NEW.status
)
BEGIN SELECT RAISE(ABORT,'Invalid stock transfer state transition'); END;
CREATE TRIGGER trg_stock_transfer_items_owner_ins BEFORE INSERT ON stock_transfer_items
WHEN NOT EXISTS(SELECT 1 FROM users u WHERE u.id=NEW.created_by AND u.store_id=NEW.store_id)
BEGIN SELECT RAISE(ABORT,'Transfer line creator must belong to the transfer store'); END;
CREATE TRIGGER trg_stock_transfer_events_owner_ins BEFORE INSERT ON stock_transfer_events
WHEN NOT EXISTS(SELECT 1 FROM users u WHERE u.id=NEW.created_by AND u.store_id=NEW.store_id)
BEGIN SELECT RAISE(ABORT,'Transfer event creator must belong to the transfer store'); END;
CREATE TRIGGER trg_stock_transfer_items_state_upd BEFORE UPDATE OF sent_quantity,received_quantity,cancelled_quantity,cost_per_unit,total_value ON stock_transfer_items
WHEN
 (NEW.sent_quantity IS NOT OLD.sent_quantity AND
  (SELECT status FROM stock_transfers WHERE id=OLD.transfer_id AND store_id=OLD.store_id)<>'DRAFT')
 OR ((NEW.received_quantity IS NOT OLD.received_quantity OR NEW.cancelled_quantity IS NOT OLD.cancelled_quantity)
  AND (SELECT status FROM stock_transfers WHERE id=OLD.transfer_id AND store_id=OLD.store_id)
      NOT IN ('IN_TRANSIT','PARTIALLY_RECEIVED'))
 OR ((NEW.cost_per_unit IS NOT OLD.cost_per_unit OR NEW.total_value IS NOT OLD.total_value)
  AND (SELECT status FROM stock_transfers WHERE id=OLD.transfer_id AND store_id=OLD.store_id)<>'DRAFT')
BEGIN SELECT RAISE(ABORT,'Transfer line update is not valid for the current transfer state'); END;
CREATE TRIGGER trg_stock_transfer_items_progress_upd BEFORE UPDATE OF sent_quantity,received_quantity,cancelled_quantity ON stock_transfer_items
WHEN NEW.sent_quantity<OLD.sent_quantity OR NEW.received_quantity<OLD.received_quantity
 OR NEW.cancelled_quantity<OLD.cancelled_quantity
 OR NEW.sent_quantity>NEW.quantity OR NEW.received_quantity>NEW.sent_quantity
 OR NEW.cancelled_quantity>NEW.sent_quantity-NEW.received_quantity
BEGIN SELECT RAISE(ABORT,'Transfer quantities must be monotonic and within sent quantity'); END;
CREATE TRIGGER trg_stock_transfer_events_immutable_upd BEFORE UPDATE ON stock_transfer_events
BEGIN SELECT RAISE(ABORT,'Transfer event history is immutable'); END;
CREATE TRIGGER trg_stock_transfer_events_immutable_del BEFORE DELETE ON stock_transfer_events
BEGIN SELECT RAISE(ABORT,'Transfer event history cannot be deleted'); END;
CREATE TRIGGER trg_stock_transfers_no_delete BEFORE DELETE ON stock_transfers
BEGIN SELECT RAISE(ABORT,'Transfer history cannot be deleted'); END;
CREATE TRIGGER trg_stock_transfer_items_no_delete BEFORE DELETE ON stock_transfer_items
BEGIN SELECT RAISE(ABORT,'Transfer line history cannot be deleted'); END;

CREATE TRIGGER trg_locations_no_deactivate_pending_transfer
BEFORE UPDATE OF is_active ON locations
WHEN OLD.is_active=1 AND NEW.is_active=0 AND EXISTS(
 SELECT 1 FROM stock_transfers t WHERE t.store_id=OLD.store_id
 AND t.status IN ('IN_TRANSIT','PARTIALLY_RECEIVED')
 AND (t.source_location_id=OLD.id OR t.destination_location_id=OLD.id)
)
BEGIN SELECT RAISE(ABORT,'Warehouse has an unresolved stock transfer'); END;

-- All transfer entities and their events enter the per-store Change Log.
CREATE TRIGGER trg_stock_transfers_log_ins AFTER INSERT ON stock_transfers
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_transfers',NEW.id,'INSERT',json_object('id',NEW.id,'store_id',NEW.store_id,
 'transfer_number',NEW.transfer_number,'source_location_id',NEW.source_location_id,
 'destination_location_id',NEW.destination_location_id,'status',NEW.status,'reason',NEW.reason,
 'created_by',NEW.created_by,'operation_id',NEW.operation_id,'device_id',NEW.device_id));
END;
CREATE TRIGGER trg_stock_transfers_log_upd AFTER UPDATE ON stock_transfers
WHEN NEW.status IS NOT OLD.status
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,old_values_json,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_transfers',NEW.id,'UPDATE',json_object('status',OLD.status),
 json_object('status',NEW.status,'sent_at',NEW.sent_at,'completed_at',NEW.completed_at,'cancelled_at',NEW.cancelled_at));
END;
CREATE TRIGGER trg_stock_transfer_items_log_ins AFTER INSERT ON stock_transfer_items
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_transfer_items',NEW.id,'INSERT',json_object('id',NEW.id,'transfer_id',NEW.transfer_id,
 'store_id',NEW.store_id,'product_id',NEW.product_id,'unit_id',NEW.unit_id,'quantity',NEW.quantity));
END;
CREATE TRIGGER trg_stock_transfer_items_log_upd AFTER UPDATE ON stock_transfer_items
WHEN NEW.sent_quantity IS NOT OLD.sent_quantity OR NEW.received_quantity IS NOT OLD.received_quantity
 OR NEW.cancelled_quantity IS NOT OLD.cancelled_quantity
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,old_values_json,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_transfer_items',NEW.id,'UPDATE',json_object('sent_quantity',OLD.sent_quantity,
 'received_quantity',OLD.received_quantity,'cancelled_quantity',OLD.cancelled_quantity),
 json_object('sent_quantity',NEW.sent_quantity,'received_quantity',NEW.received_quantity,
 'cancelled_quantity',NEW.cancelled_quantity,'cost_per_unit',NEW.cost_per_unit,'total_value',NEW.total_value));
END;
CREATE TRIGGER trg_stock_transfer_events_log_ins AFTER INSERT ON stock_transfer_events
BEGIN
 INSERT INTO change_log(store_id,sync_cursor,table_name,record_uuid,operation,new_values_json)
 VALUES(NEW.store_id,(SELECT COALESCE(MAX(sync_cursor),0)+1 FROM change_log WHERE store_id=NEW.store_id),
 'stock_transfer_events',NEW.id,'INSERT',json_object('id',NEW.id,'transfer_id',NEW.transfer_id,
 'store_id',NEW.store_id,'action',NEW.action,'operation_id',NEW.operation_id,
 'device_id',NEW.device_id,'created_by',NEW.created_by,'details_json',NEW.details_json));
END;

COMMIT;
PRAGMA foreign_keys=ON;
