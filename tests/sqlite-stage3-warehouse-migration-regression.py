import pathlib
import sqlite3

ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = (ROOT / "docs" / "SQLITE_MIGRATION_PHASE3_WAREHOUSES.sql").read_text(encoding="utf-8")

def uuid(n):
    return f"a3000000-0000-4000-8000-{n:012d}"

db = sqlite3.connect(":memory:")
db.execute("PRAGMA foreign_keys=ON")
db.executescript(f"""
CREATE TABLE stores(id TEXT PRIMARY KEY,name TEXT NOT NULL);
CREATE TABLE products(id TEXT PRIMARY KEY,store_id TEXT NOT NULL,cost_price NUMERIC NOT NULL DEFAULT 10,primary_unit_id TEXT NOT NULL DEFAULT 'pcs',is_active INTEGER NOT NULL DEFAULT 1,FOREIGN KEY(store_id) REFERENCES stores(id));
CREATE TABLE users(id TEXT PRIMARY KEY,store_id TEXT NOT NULL,FOREIGN KEY(store_id) REFERENCES stores(id));
CREATE TABLE units(id TEXT PRIMARY KEY);
CREATE TABLE locations(
  id TEXT PRIMARY KEY CHECK(id IN ('main','warehouse','storage')),
  name TEXT NOT NULL,is_default INTEGER DEFAULT 0
);
CREATE TABLE stock(
  id TEXT PRIMARY KEY,product_id TEXT NOT NULL,location_id TEXT NOT NULL DEFAULT 'main',
  quantity NUMERIC NOT NULL DEFAULT 0,reserved_quantity NUMERIC NOT NULL DEFAULT 0,last_updated TEXT DEFAULT (datetime('now')),
  FOREIGN KEY(product_id) REFERENCES products(id),
  FOREIGN KEY(location_id) REFERENCES locations(id)
);
CREATE TABLE stock_movements(
  id TEXT PRIMARY KEY,product_id TEXT NOT NULL,location_id TEXT NOT NULL DEFAULT 'main',
  type TEXT NOT NULL,quantity NUMERIC NOT NULL,unit_id TEXT NOT NULL,
  cost_per_unit NUMERIC NOT NULL,total_value NUMERIC NOT NULL,reference_id TEXT,reference_type TEXT,
  batch_number TEXT,expiry_date TEXT,reason TEXT,user_id TEXT NOT NULL,
  sync_status TEXT DEFAULT 'PENDING',synced_at TEXT,created_at TEXT DEFAULT (datetime('now')),
  FOREIGN KEY(product_id) REFERENCES products(id),
  FOREIGN KEY(user_id) REFERENCES users(id)
);
CREATE TABLE stock_adjustments(
  id TEXT PRIMARY KEY,store_id TEXT NOT NULL,product_id TEXT NOT NULL,
  adjustment_number TEXT NOT NULL,adjustment_type TEXT NOT NULL,reason TEXT NOT NULL,
  quantity NUMERIC NOT NULL,unit_id TEXT NOT NULL,cost_per_unit NUMERIC NOT NULL,
  total_value NUMERIC NOT NULL,created_by TEXT NOT NULL,created_at TEXT DEFAULT (datetime('now')),
  FOREIGN KEY(store_id) REFERENCES stores(id),
  FOREIGN KEY(product_id) REFERENCES products(id),
  FOREIGN KEY(created_by) REFERENCES users(id)
);
CREATE TABLE change_log(
  id INTEGER PRIMARY KEY AUTOINCREMENT,store_id TEXT NOT NULL,sync_cursor INTEGER NOT NULL,
  table_name TEXT NOT NULL,record_uuid TEXT NOT NULL,operation TEXT NOT NULL,
  old_values_json TEXT,new_values_json TEXT,created_at TEXT DEFAULT (datetime('now'))
);
INSERT INTO stores VALUES ('{uuid(1)}','Store A'),('{uuid(2)}','Store B');
INSERT INTO users VALUES ('{uuid(11)}','{uuid(1)}'),('{uuid(12)}','{uuid(2)}');
INSERT INTO products(id,store_id) VALUES ('{uuid(21)}','{uuid(1)}'),('{uuid(22)}','{uuid(2)}');
INSERT INTO units VALUES ('pcs');
INSERT INTO locations VALUES
 ('main','Main',1),('warehouse','Warehouse',0),('storage','Storage',0);
INSERT INTO stock(id,product_id,location_id,quantity,reserved_quantity) VALUES
 ('{uuid(31)}','{uuid(21)}','main',12,2),
 ('{uuid(32)}','{uuid(22)}','warehouse',7,1);
INSERT INTO stock_movements(id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,user_id) VALUES
 ('{uuid(41)}','{uuid(21)}','main','IN',12,'pcs',10,120,'{uuid(11)}'),
 ('{uuid(42)}','{uuid(22)}','warehouse','IN',7,'pcs',20,140,'{uuid(12)}');
INSERT INTO stock_adjustments(id,store_id,product_id,adjustment_number,adjustment_type,reason,quantity,unit_id,cost_per_unit,total_value,created_by)
VALUES ('{uuid(51)}','{uuid(1)}','{uuid(21)}','ST3-ADJ-1','INCREASE','legacy fixture',2,'pcs',10,20,'{uuid(11)}');
""")
db.commit()

db.executescript(MIGRATION)
db.execute("PRAGMA foreign_keys=ON")
# D-016 upgrade removes the legacy non-negative CHECK while requiring
# operation/device/reason evidence before a local stock balance can go below zero.
NEGATIVE_MIGRATION = (ROOT / "docs" / "SQLITE_MIGRATION_PHASE3_NEGATIVE_STOCK.sql").read_text(encoding="utf-8")
# Capture the exact SQLite statement/trigger context if an upgrade fails.
migration_trace = []
db.set_trace_callback(lambda statement: migration_trace.append(statement))
try:
    db.executescript(NEGATIVE_MIGRATION)
except sqlite3.Error:
    print("SQLite negative-stock migration trace (last 25 statements):")
    for statement in migration_trace[-25:]:
        print(f"  {statement}")
    raise
finally:
    db.set_trace_callback(None)
db.execute("PRAGMA foreign_keys=ON")

# Legacy rows are remapped to independent per-store UUID locations without losing balances.
locations = db.execute("SELECT store_id,code,id FROM locations ORDER BY store_id,code").fetchall()
assert len(locations) == 6, locations
assert len({row[2] for row in locations}) == 6, locations
assert all(len(row[2]) == 36 for row in locations), locations
assert db.execute("SELECT COUNT(*) FROM locations WHERE store_id=? AND code='main' AND is_default=1", (uuid(1),)).fetchone()[0] == 1
assert db.execute("""
 SELECT COUNT(*) FROM stock s JOIN locations l ON l.id=s.location_id AND l.store_id=s.store_id
 WHERE s.product_id=? AND s.store_id=? AND l.code='main' AND s.quantity=12 AND s.reserved_quantity=2
""", (uuid(21),uuid(1))).fetchone()[0] == 1
assert db.execute("""
 SELECT COUNT(*) FROM stock_movements m JOIN locations l ON l.id=m.location_id AND l.store_id=m.store_id
 WHERE m.product_id=? AND m.store_id=? AND l.code='main'
""", (uuid(21),uuid(1))).fetchone()[0] == 1
assert db.execute("""
 SELECT COUNT(*) FROM stock_adjustments a JOIN locations l ON l.id=a.location_id AND l.store_id=a.store_id
 WHERE a.id=? AND l.code='main'
""", (uuid(51),)).fetchone()[0] == 1

# A newly created store receives its own default locations, and those rows enter Change Log.
new_store = uuid(3)
db.execute("INSERT INTO stores(id,name) VALUES (?,?)", (new_store,"Store C"))
assert db.execute("SELECT COUNT(*) FROM locations WHERE store_id=?", (new_store,)).fetchone()[0] == 3
assert db.execute("SELECT COUNT(*) FROM change_log WHERE store_id=? AND table_name='locations' AND operation='INSERT'", (new_store,)).fetchone()[0] == 3

# Cross-store and inactive warehouse writes are rejected for all inventory entities.
store_a_main = db.execute("SELECT id FROM locations WHERE store_id=? AND code='main'", (uuid(1),)).fetchone()[0]
store_b_main = db.execute("SELECT id FROM locations WHERE store_id=? AND code='main'", (uuid(2),)).fetchone()[0]
for statement, params in [
    ("INSERT INTO stock(id,product_id,location_id,quantity,reserved_quantity,store_id) VALUES (?,?,?,?,?,?)",
     (uuid(61),uuid(21),store_b_main,1,0,uuid(1))),
    ("INSERT INTO stock_movements(id,product_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,user_id,store_id) VALUES (?,?,?,?,?,?,?,?,?,?)",
     (uuid(62),uuid(21),store_b_main,"IN",1,"pcs",10,10,uuid(11),uuid(1))),
    ("INSERT INTO stock_adjustments(id,store_id,product_id,adjustment_number,adjustment_type,reason,quantity,unit_id,cost_per_unit,total_value,created_by,location_id) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
     (uuid(63),uuid(1),uuid(21),"ST3-ADJ-X","INCREASE","cross store",1,"pcs",10,10,uuid(11),store_b_main)),
]:
    try:
        db.execute(statement, params)
        raise AssertionError("Cross-store inventory write unexpectedly succeeded")
    except sqlite3.IntegrityError:
        pass

db.execute("UPDATE locations SET is_active=0 WHERE id=? AND store_id=?", (store_a_main,uuid(1)))
try:
    db.execute("INSERT INTO stock(id,product_id,location_id,quantity,reserved_quantity,store_id) VALUES (?,?,?,?,?,?)",
               (uuid(64),uuid(21),store_a_main,1,0,uuid(1)))
    raise AssertionError("Inactive warehouse accepted a stock write")
except sqlite3.IntegrityError:
    pass

# Negative balances are rejected without an authorized movement.
store_a_main = db.execute("SELECT id FROM locations WHERE store_id=? AND code='main'", (uuid(1),)).fetchone()[0]
db.execute("UPDATE locations SET is_active=1 WHERE id=? AND store_id=?", (store_a_main,uuid(1)))
db.execute("UPDATE stock SET quantity=0,reserved_quantity=0 WHERE product_id=? AND store_id=?",
           (uuid(21),uuid(1)))
try:
    db.execute("UPDATE stock SET quantity=-1 WHERE product_id=? AND store_id=?",
               (uuid(21),uuid(1)))
    raise AssertionError("Negative stock was accepted without an authorization movement")
except sqlite3.IntegrityError:
    pass

operation = uuid(71)
device = uuid(72)
db.execute(
    """INSERT INTO stock_movements
       (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
        reference_id,reference_type,reason,user_id,operation_id,device_id,shortage_quantity,negative_stock_authorized)
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
    (uuid(73),uuid(21),uuid(1),store_a_main,"OUT",1,"pcs",10,10,None,None,
     "approved offline negative sale",uuid(11),operation,device,1,1)
)
db.execute("UPDATE stock SET quantity=-1,last_operation_id=? WHERE product_id=? AND store_id=?",
           (operation,uuid(21),uuid(1)))
assert db.execute("SELECT quantity,last_operation_id FROM stock WHERE product_id=? AND store_id=?",
                  (uuid(21),uuid(1))).fetchone() == (-1,operation)

# Movement and adjustment evidence cannot claim authorization without a device.
try:
    db.execute(
        """INSERT INTO stock_movements
           (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
            reason,user_id,operation_id,shortage_quantity,negative_stock_authorized)
           VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
        (uuid(74),uuid(21),uuid(1),store_a_main,"OUT",1,"pcs",10,10,
         "missing device",uuid(11),uuid(75),1,1)
    )
    raise AssertionError("Negative movement without device id was accepted")
except sqlite3.IntegrityError:
    pass

db.execute(
    """INSERT INTO stock_adjustments
       (id,store_id,product_id,adjustment_number,adjustment_type,reason,quantity,unit_id,
        cost_per_unit,total_value,created_by,location_id,operation_id,device_id,
        shortage_quantity,negative_stock_authorized)
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
    (uuid(76),uuid(1),uuid(21),"ST3-NEG-1","DECREASE","approved offline adjustment",1,
     "pcs",10,10,uuid(11),store_a_main,uuid(77),device,1,1)
)
assert db.execute(
    "SELECT COUNT(*) FROM change_log WHERE table_name='stock_movements' AND operation='INSERT' AND record_uuid=?",
    (uuid(73),)
).fetchone()[0] == 1
assert db.execute(
    "SELECT COUNT(*) FROM change_log WHERE table_name='stock_adjustments' AND operation='INSERT' AND record_uuid=?",
    (uuid(76),)
).fetchone()[0] == 1

# Upgrade the transfer contract without losing the existing D-016 evidence.
TRANSFER_MIGRATION = (ROOT / "docs" / "SQLITE_MIGRATION_PHASE3_STOCK_TRANSFERS.sql").read_text(encoding="utf-8")
INVENTORY_COUNT_MIGRATION = (ROOT / "docs" / "SQLITE_MIGRATION_PHASE3_INVENTORY_COUNT_AND_LEDGER.sql").read_text(encoding="utf-8")
db.executescript(TRANSFER_MIGRATION)
assert db.execute("PRAGMA foreign_keys").fetchone()[0] == 1
assert db.execute("SELECT COUNT(*) FROM stock_movements WHERE id=?", (uuid(73),)).fetchone()[0] == 1
assert db.execute("SELECT negative_stock_authorized,operation_id,device_id FROM stock_movements WHERE id=?",
                  (uuid(73),)).fetchone() == (1,operation,device)

# Local transfer model: the destination remains untouched until a receipt is recorded.
db.execute("UPDATE stock SET quantity=10,reserved_quantity=0 WHERE product_id=? AND store_id=?",
           (uuid(21),uuid(1)))
store_a_warehouse = db.execute("SELECT id FROM locations WHERE store_id=? AND code='warehouse'",
                               (uuid(1),)).fetchone()[0]
transfer = uuid(80)
transfer_op = uuid(81)
db.execute(
    """INSERT INTO stock_transfers
       (id,store_id,transfer_number,source_location_id,destination_location_id,status,reason,
        created_by,device_id,operation_id)
       VALUES (?,?,?,?,?,'DRAFT','local stock rebalance',?,?,?)""",
    (transfer,uuid(1),"TR-SQLITE-001",store_a_main,store_a_warehouse,uuid(11),device,transfer_op)
)
item = uuid(82)
db.execute(
    """INSERT INTO stock_transfer_items
       (id,transfer_id,store_id,product_id,unit_id,quantity,created_by)
       VALUES (?,?,?,?,?,5,?)""",
    (item,transfer,uuid(1),uuid(21),"pcs",uuid(11))
)
db.execute("INSERT INTO stock(id,product_id,store_id,location_id,quantity,reserved_quantity) VALUES (?,?,?,?,0,0)",
           (uuid(83),uuid(21),uuid(1),store_a_warehouse))
# A send is one atomic local transaction: source down, movement out, transfer state/event.
db.commit()
db.execute("BEGIN IMMEDIATE")
db.execute("UPDATE stock SET quantity=quantity-5 WHERE product_id=? AND store_id=? AND location_id=? AND quantity-reserved_quantity>=5",
           (uuid(21),uuid(1),store_a_main))
assert db.execute("SELECT changes()").fetchone()[0] == 1
db.execute("""INSERT INTO stock_movements
 (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
  reference_id,reference_type,reason,user_id)
 VALUES (?,?,?,?, 'TRANSFER_OUT',5,'pcs',10,50,?,'transfer','send',?)""",
 (uuid(84),uuid(21),uuid(1),store_a_main,transfer,uuid(11)))
db.execute("UPDATE stock_transfer_items SET sent_quantity=5,cost_per_unit=10,total_value=50 WHERE id=?",
           (item,))
db.execute("UPDATE stock_transfers SET status='IN_TRANSIT' WHERE id=?", (transfer,))
db.execute("""INSERT INTO stock_transfer_events(id,transfer_id,store_id,action,operation_id,device_id,created_by)
 VALUES (?,?,?,?,?,?,?)""", (uuid(85),transfer,uuid(1),"SENT",uuid(86),device,uuid(11)))
db.commit()
assert db.execute("SELECT quantity FROM stock WHERE product_id=? AND location_id=?",
                  (uuid(21),store_a_main)).fetchone()[0] == 5
assert db.execute("SELECT quantity FROM stock WHERE product_id=? AND location_id=?",
                  (uuid(21),store_a_warehouse)).fetchone()[0] == 0
# Warehouse deactivation is blocked while the transfer is in transit.
try:
    db.execute("UPDATE locations SET is_active=0 WHERE id=?", (store_a_warehouse,))
    raise AssertionError("Warehouse with an in-transit transfer was deactivated")
except sqlite3.IntegrityError:
    pass
db.commit()
# Over-receipt is rejected by the transfer-line aggregate constraint.
try:
    db.execute("UPDATE stock_transfer_items SET received_quantity=6 WHERE id=?", (item,))
    raise AssertionError("Over-receipt was accepted")
except sqlite3.IntegrityError:
    pass
db.commit()
# Partial receipt of 2 units updates destination only after the receipt movement.
db.execute("BEGIN IMMEDIATE")
db.execute("UPDATE stock SET quantity=quantity+2 WHERE product_id=? AND location_id=?",
           (uuid(21),store_a_warehouse))
db.execute("""INSERT INTO stock_movements
 (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
  reference_id,reference_type,reason,user_id)
 VALUES (?,?,?,?, 'TRANSFER_IN',2,'pcs',10,20,?,'transfer','receive',?)""",
 (uuid(87),uuid(21),uuid(1),store_a_warehouse,transfer,uuid(11)))
db.execute("UPDATE stock_transfer_items SET received_quantity=2 WHERE id=?", (item,))
db.execute("UPDATE stock_transfers SET status='PARTIALLY_RECEIVED' WHERE id=?", (transfer,))
db.execute("""INSERT INTO stock_transfer_events(id,transfer_id,store_id,action,operation_id,device_id,created_by)
 VALUES (?,?,?,?,?,?,?)""", (uuid(88),transfer,uuid(1),"RECEIVED",uuid(89),device,uuid(11)))
db.commit()
# Cancellation returns only the unreceived 3 units to the source.
db.execute("BEGIN IMMEDIATE")
db.execute("UPDATE stock SET quantity=quantity+3 WHERE product_id=? AND location_id=?",
           (uuid(21),store_a_main))
db.execute("""INSERT INTO stock_movements
 (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
  reference_id,reference_type,reason,user_id)
 VALUES (?,?,?,?, 'TRANSFER_RETURN',3,'pcs',10,30,?,'transfer','cancel remainder',?)""",
 (uuid(90),uuid(21),uuid(1),store_a_main,transfer,uuid(11)))
db.execute("UPDATE stock_transfer_items SET cancelled_quantity=3 WHERE id=?", (item,))
db.execute("UPDATE stock_transfers SET status='CANCELLED' WHERE id=?", (transfer,))
db.execute("""INSERT INTO stock_transfer_events(id,transfer_id,store_id,action,operation_id,device_id,created_by)
 VALUES (?,?,?,?,?,?,?)""", (uuid(91),transfer,uuid(1),"CANCELLED",uuid(92),device,uuid(11)))
db.commit()
assert db.execute("SELECT quantity FROM stock WHERE product_id=? AND location_id=?",
                  (uuid(21),store_a_main)).fetchone()[0] == 8
assert db.execute("SELECT quantity FROM stock WHERE product_id=? AND location_id=?",
                  (uuid(21),store_a_warehouse)).fetchone()[0] == 2
assert db.execute("SELECT sent_quantity,received_quantity,cancelled_quantity FROM stock_transfer_items WHERE id=?",
                  (item,)).fetchone() == (5,2,3)
assert db.execute("SELECT COUNT(*) FROM stock_movements WHERE reference_type='transfer' AND reference_id=?",
                  (transfer,)).fetchone()[0] == 3
assert db.execute("SELECT COUNT(*) FROM change_log WHERE table_name='stock_transfer_events' AND record_uuid IN (?,?,?)",
                  (uuid(85),uuid(88),uuid(91))).fetchone()[0] == 3
# Cross-store warehouse and product references cannot be inserted.
try:
    db.execute("""INSERT INTO stock_transfers
      (id,store_id,transfer_number,source_location_id,destination_location_id,reason,created_by,operation_id)
      VALUES (?,?,?,?,?,'cross store',?,?)""",
      (uuid(93),uuid(1),"TR-SQLITE-X",store_a_main,store_b_main,uuid(11),uuid(94)))
    raise AssertionError("Cross-store transfer warehouse was accepted")
except sqlite3.IntegrityError:
    pass
try:
    db.execute("DELETE FROM stock_transfer_events WHERE id=?", (uuid(85),))
    raise AssertionError("Transfer event history was deleted")
except sqlite3.IntegrityError:
    pass


# Stage 3 D-E: existing SQLite database upgrade, auditable count workflow and ledger reconciliation.
db.executescript(INVENTORY_COUNT_MIGRATION)
assert db.execute("SELECT COUNT(*) FROM stock_ledger_baselines WHERE store_id=?", (uuid(1),)).fetchone()[0] >= 1
assert db.execute("SELECT COUNT(*) FROM stock_count_sessions").fetchone()[0] == 0

# D-021 partial count for the main warehouse.
count_session = uuid(160)
count_item = uuid(161)
count_device = uuid(72)
snapshot_sequence = db.execute("SELECT COALESCE(MAX(ledger_sequence),0) FROM stock_movements").fetchone()[0]
db.execute("BEGIN IMMEDIATE")
db.execute(
    """INSERT INTO stock_count_sessions
       (id,store_id,location_id,count_number,count_mode,status,snapshot_sequence,created_by,device_id,operation_id)
       VALUES (?,?,?,'D021-SQLITE-PARTIAL','PARTIAL','COUNTING',?,?,?,?)""",
    (count_session,uuid(1),store_a_main,snapshot_sequence,uuid(11),count_device,uuid(162))
)
db.execute(
    """INSERT INTO stock_count_items
       (id,session_id,store_id,product_id,unit_id,system_quantity,reserved_quantity)
       VALUES (?,?,?,?, 'pcs',8,0)""",
    (count_item,count_session,uuid(1),uuid(21))
)
db.execute("""INSERT INTO stock_count_events
 (id,session_id,store_id,action,operation_id,device_id,created_by,details_json)
 VALUES (?,?,?,'CREATED',?,?,?,?)""",
 (uuid(184),count_session,uuid(1),uuid(185),count_device,uuid(11),'{"mode":"PARTIAL"}'))
db.execute("UPDATE stock_count_items SET counted_quantity=7,reason='Physical count shortage',counted_by=?,counted_at=datetime('now') WHERE id=?",
           (uuid(11),count_item))
db.execute("INSERT INTO stock_count_events(id,session_id,store_id,action,operation_id,device_id,created_by,details_json) VALUES (?,?,?,'COUNT_RECORDED',?,?,?,?)",
           (uuid(186),count_session,uuid(1),uuid(187),count_device,uuid(11),'{"counted_quantity":7,"variance":-1}'))
db.execute("UPDATE stock_count_sessions SET status='SUBMITTED',submitted_by=? WHERE id=?",
           (uuid(11),count_session))
db.execute("INSERT INTO stock_count_events(id,session_id,store_id,action,operation_id,device_id,created_by,details_json) VALUES (?,?,?,'SUBMITTED',?,?,?,?)",
           (uuid(188),count_session,uuid(1),uuid(189),count_device,uuid(11),'{"discrepancies":1}'))
count_adjustment = uuid(163)
db.execute(
    """INSERT INTO stock_adjustments
       (id,store_id,product_id,adjustment_number,adjustment_type,reason,quantity,unit_id,
        cost_per_unit,total_value,created_by,location_id)
       VALUES (?,?,?,'D021-SQLITE-ADJ','DECREASE','Physical count shortage',1,'pcs',10,10,?,?)""",
    (count_adjustment,uuid(1),uuid(21),uuid(11),store_a_main)
)
db.execute("UPDATE stock SET quantity=quantity-1 WHERE product_id=? AND store_id=? AND location_id=?",
           (uuid(21),uuid(1),store_a_main))
db.execute(
    """INSERT INTO stock_movements
       (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,
        reference_id,reference_type,reason,user_id)
       VALUES (?,?,?,?,'ADJUSTMENT',1,'pcs',10,10,?,'adjustment','Physical count shortage',?)""",
    (uuid(164),uuid(21),uuid(1),store_a_main,count_adjustment,uuid(11))
)
db.execute("UPDATE stock_count_items SET approved_adjustment_id=? WHERE id=?",
           (count_adjustment,count_item))
db.execute("UPDATE stock_count_sessions SET status='APPROVED',approved_by=?,approved_at=datetime('now'),approval_operation_id=? WHERE id=?",
           (uuid(11),uuid(165),count_session))
db.execute("INSERT INTO stock_count_events(id,session_id,store_id,action,operation_id,device_id,created_by,details_json) VALUES (?,?,?,'APPROVED',?,?,?,?)",
           (uuid(190),count_session,uuid(1),uuid(191),count_device,uuid(11),'{"adjustments_applied":1}'))
db.commit()
assert db.execute("SELECT COUNT(*) FROM change_log WHERE table_name='stock_count_events' AND store_id=? AND record_uuid IN (?,?,?,?)",
                  (uuid(1),uuid(184),uuid(186),uuid(188),uuid(190))).fetchone()[0] == 4
assert db.execute("SELECT status FROM stock_count_sessions WHERE id=?", (count_session,)).fetchone()[0] == 'APPROVED'
assert db.execute("SELECT quantity FROM stock WHERE product_id=? AND store_id=? AND location_id=?",
                  (uuid(21),uuid(1),store_a_main)).fetchone()[0] == 7

# Approved count items and sessions cannot be edited or reopened.
for sql, params, message in [
    ("UPDATE stock_count_items SET counted_quantity=6 WHERE id=?", (count_item,), "Approved count item was editable"),
    ("UPDATE stock_count_sessions SET status='COUNTING' WHERE id=?", (count_session,), "Approved count session was reopened"),
]:
    try:
        db.execute(sql, params)
        raise AssertionError(message)
    except sqlite3.IntegrityError:
        pass
    db.commit()

# A discrepancy without a reason is rejected at the local database boundary.
try:
    db.execute(
        """INSERT INTO stock_count_items(id,session_id,store_id,product_id,unit_id,system_quantity,reserved_quantity,counted_quantity)
           VALUES (?,?,?,?, 'pcs',7,0,6)""",
        (uuid(166),count_session,uuid(1),uuid(21))
    )
    raise AssertionError("Count discrepancy without reason was accepted")
except sqlite3.IntegrityError:
    pass
db.commit()

# A count snapshot becomes stale after an unrelated movement and cannot be approved.
stale_session = uuid(167)
stale_item = uuid(168)
stale_snapshot = db.execute("SELECT COALESCE(MAX(ledger_sequence),0) FROM stock_movements").fetchone()[0]
db.execute("BEGIN IMMEDIATE")
db.execute(
    """INSERT INTO stock_count_sessions
       (id,store_id,location_id,count_number,count_mode,status,snapshot_sequence,created_by,device_id,operation_id)
       VALUES (?,?,?,'D021-SQLITE-STALE','PARTIAL','COUNTING',?,?,?,?)""",
    (stale_session,uuid(1),store_a_main,stale_snapshot,uuid(11),count_device,uuid(169))
)
db.execute("""INSERT INTO stock_count_items
  (id,session_id,store_id,product_id,unit_id,system_quantity,reserved_quantity,counted_quantity,reason,counted_by)
  VALUES (?,?,?,?,'pcs',7,0,7,'Stale count fixture',?)""",
  (stale_item,stale_session,uuid(1),uuid(21),uuid(11)))
db.execute("UPDATE stock_count_sessions SET status='SUBMITTED',submitted_by=? WHERE id=?",
           (uuid(11),stale_session))
external_adjustment = uuid(170)
db.execute("""INSERT INTO stock_adjustments
 (id,store_id,product_id,adjustment_number,adjustment_type,reason,quantity,unit_id,cost_per_unit,total_value,created_by,location_id)
 VALUES (?,?,?,'D021-EXTERNAL','INCREASE','Movement after snapshot',1,'pcs',10,10,?,?)""",
 (external_adjustment,uuid(1),uuid(21),uuid(11),store_a_main))
db.execute("UPDATE stock SET quantity=quantity+1 WHERE product_id=? AND store_id=? AND location_id=?",
           (uuid(21),uuid(1),store_a_main))
db.execute("""INSERT INTO stock_movements
 (id,product_id,store_id,location_id,type,quantity,unit_id,cost_per_unit,total_value,reference_id,reference_type,reason,user_id)
 VALUES (?,?,?,?,'ADJUSTMENT',1,'pcs',10,10,?,'adjustment','Movement after snapshot',?)""",
 (uuid(171),uuid(21),uuid(1),store_a_main,external_adjustment,uuid(11)))
db.commit()
try:
    db.execute("UPDATE stock_count_sessions SET status='APPROVED',approved_by=?,approved_at=datetime('now') WHERE id=?",
               (uuid(11),stale_session))
    raise AssertionError("Stale inventory count snapshot was approved")
except sqlite3.IntegrityError:
    pass
db.commit()

# Full count mode snapshots all active products in the selected warehouse.
full_session = uuid(172)
db.execute("BEGIN IMMEDIATE")
full_snapshot = db.execute("SELECT COALESCE(MAX(ledger_sequence),0) FROM stock_movements").fetchone()[0]
db.execute(
    """INSERT INTO stock_count_sessions
       (id,store_id,location_id,count_number,count_mode,status,snapshot_sequence,created_by,device_id,operation_id)
       VALUES (?,?,?,'D021-SQLITE-FULL','FULL','COUNTING',?,?,?,?)""",
    (full_session,uuid(1),store_a_main,full_snapshot,uuid(11),count_device,uuid(173))
)
full_products = db.execute(
    """SELECT p.id,p.store_id,p.primary_unit_id,COALESCE(s.quantity,0),COALESCE(s.reserved_quantity,0)
       FROM products p LEFT JOIN stock s ON s.product_id=p.id AND s.store_id=p.store_id AND s.location_id=?
       WHERE p.store_id=? AND p.is_active=1""",
    (store_a_main,uuid(1))
).fetchall()
for index,(product_id,store_id,unit_id,quantity,reserved) in enumerate(full_products, start=174):
    db.execute(
        """INSERT INTO stock_count_items(id,session_id,store_id,product_id,unit_id,system_quantity,reserved_quantity)
           VALUES (?,?,?,?,?,?,?)""",
        (uuid(index),full_session,store_id,product_id,unit_id,quantity,reserved)
    )
db.commit()
assert db.execute("SELECT COUNT(*) FROM stock_count_items WHERE session_id=?", (full_session,)).fetchone()[0] >= 1

# Ledger quantity and value reconcile to opening baseline plus signed movements.
ledger_rows = db.execute(
    """SELECT actual_quantity,expected_quantity,unclassified_adjustments,ledger_value
       FROM v_stock_ledger_reconciliation WHERE store_id=?""",
    (uuid(1),)
).fetchall()
assert ledger_rows and all(float(a)==float(e) and u==0 and abs(float(value)-float(a)*10)<0.0001
                           for a,e,u,value in ledger_rows), ledger_rows
assert not db.execute("PRAGMA foreign_key_check").fetchall()
print("PASS: SQLite warehouse, D-016, transfer, D-021 count and stock-ledger reconciliation regressions")
db.close()
