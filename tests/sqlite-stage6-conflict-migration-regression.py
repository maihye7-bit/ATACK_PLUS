import pathlib
import sqlite3

ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = (ROOT / "docs" / "SQLITE_MIGRATION_PHASE6_CONFLICT_RESOLUTION.sql").read_text(encoding="utf-8")

STORE = "a1000000-0000-4000-8000-000000000001"
OWNER = "a3000000-0000-4000-8000-000000000001"
CONFLICT = "a9000000-0000-4000-8000-000000000001"
RECORD = "a8000000-0000-4000-8000-000000000001"


def old_database():
    db = sqlite3.connect(":memory:")
    db.execute("PRAGMA foreign_keys=ON")
    db.executescript("""
    CREATE TABLE stores(id TEXT PRIMARY KEY,name TEXT NOT NULL);
    CREATE TABLE users(id TEXT PRIMARY KEY,store_id TEXT NOT NULL,FOREIGN KEY(store_id) REFERENCES stores(id));
    CREATE TABLE sync_conflicts (
        id TEXT PRIMARY KEY CHECK(length(id)=36),
        store_id TEXT NOT NULL CHECK(length(store_id)=36),
        table_name TEXT NOT NULL,
        record_uuid TEXT NOT NULL CHECK(length(record_uuid)=36),
        conflict_type TEXT NOT NULL CHECK(conflict_type IN ('INVENTORY','INVOICE','CUSTOMER_DEBT','SUPPLIER_DEBT','PRICE','DUPLICATE')),
        local_record_json TEXT NOT NULL,
        remote_record_json TEXT NOT NULL,
        resolution_status TEXT DEFAULT 'PENDING' CHECK(resolution_status IN ('PENDING','ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE')),
        resolution_notes TEXT,
        resolved_by TEXT CHECK(length(resolved_by)=36),
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        resolved_at TEXT,
        FOREIGN KEY(store_id) REFERENCES stores(id),
        FOREIGN KEY(resolved_by) REFERENCES users(id)
    );
    CREATE INDEX idx_conflicts_pending ON sync_conflicts(resolution_status) WHERE resolution_status='PENDING';
    CREATE TRIGGER trg_sync_conflicts_resolved_at
    AFTER UPDATE ON sync_conflicts FOR EACH ROW
    WHEN NEW.resolution_status != OLD.resolution_status AND NEW.resolved_at IS OLD.resolved_at
    BEGIN
      UPDATE sync_conflicts SET resolved_at=strftime('%Y-%m-%d %H:%M:%f','now') WHERE id=OLD.id;
    END;
    """)
    db.execute("INSERT INTO stores VALUES (?,?)", (STORE, "Stage 6 SQLite Store"))
    db.execute("INSERT INTO users VALUES (?,?)", (OWNER, STORE))
    db.execute("""
      INSERT INTO sync_conflicts(
        id,store_id,table_name,record_uuid,conflict_type,
        local_record_json,remote_record_json,resolution_status,
        resolution_notes,resolved_by,created_at
      ) VALUES (?,?,?,?,?,?,?,?,?,?,?)
    """, (
        CONFLICT, STORE, "categories", RECORD, "DUPLICATE",
        '{"id":"%s","store_id":"%s","name":"local"}' % (RECORD, STORE),
        '{"id":"%s","store_id":"%s","name":"remote"}' % (RECORD, STORE),
        "PENDING", "legacy note", OWNER, "2026-11-29 10:00:00"
    ))
    db.commit()
    return db


# Upgrade preserves the conflict queue, adds the terminal logical-delete state
# and request hash, and restores indexes/triggers/FK enforcement.
db = old_database()
db.executescript(MIGRATION)
assert db.execute("PRAGMA foreign_keys").fetchone()[0] == 1
assert db.execute("PRAGMA foreign_key_check").fetchall() == []
row = db.execute("""
 SELECT store_id,table_name,record_uuid,conflict_type,resolution_status,
        resolution_notes,resolved_by,created_at,resolved_at,resolution_request_hash
 FROM sync_conflicts WHERE id=?
""", (CONFLICT,)).fetchone()
assert row == (
    STORE, "categories", RECORD, "DUPLICATE", "PENDING",
    "legacy note", OWNER, "2026-11-29 10:00:00", None, None
), row

# ACCEPT_DELETE is a supported local decision state and the legacy timestamp
# trigger still stamps resolution time.
db.execute(
    "UPDATE sync_conflicts SET resolution_status='ACCEPT_DELETE' WHERE id=?",
    (CONFLICT,)
)
resolved_at = db.execute(
    "SELECT resolved_at FROM sync_conflicts WHERE id=?", (CONFLICT,)
).fetchone()[0]
assert resolved_at is not None

# A valid SHA-256 hex request fingerprint is accepted; malformed hashes fail.
hash_value = "a" * 64
db.execute(
    "UPDATE sync_conflicts SET resolution_request_hash=? WHERE id=?",
    (hash_value, CONFLICT)
)
try:
    db.execute(
        "UPDATE sync_conflicts SET resolution_request_hash='not-a-hash' WHERE id=?",
        (CONFLICT,)
    )
    raise AssertionError("Malformed resolution request hash was accepted")
except sqlite3.IntegrityError:
    pass

# The partial unique index allows one pending decision per target, but releases
# the target when its existing conflict is resolved.
second_conflict = "a9000000-0000-4000-8000-000000000002"
try:
    db.execute("""
      INSERT INTO sync_conflicts(id,store_id,table_name,record_uuid,conflict_type,
        local_record_json,remote_record_json)
      VALUES (?,?,?,?,?,?,?)
    """, (
        second_conflict, STORE, "categories", RECORD, "DUPLICATE",
        '{"id":"%s","store_id":"%s"}' % (RECORD, STORE),
        '{"id":"%s","store_id":"%s"}' % (RECORD, STORE)
    ))
    raise AssertionError("A second pending conflict for the same target was accepted")
except sqlite3.IntegrityError:
    pass

db.execute("UPDATE sync_conflicts SET resolution_status='ACCEPT_REMOTE' WHERE id=?", (CONFLICT,))
db.execute("""
  INSERT INTO sync_conflicts(id,store_id,table_name,record_uuid,conflict_type,
    local_record_json,remote_record_json)
  VALUES (?,?,?,?,?,?,?)
""", (
    second_conflict, STORE, "categories", RECORD, "DUPLICATE",
    '{"id":"%s","store_id":"%s"}' % (RECORD, STORE),
    '{"id":"%s","store_id":"%s"}' % (RECORD, STORE)
))
assert db.execute("SELECT COUNT(*) FROM sync_conflicts WHERE resolution_status='PENDING'").fetchone()[0] == 1

# Fail closed if a legacy DB already contains duplicate pending conflicts.
legacy = old_database()
second_record = "a8000000-0000-4000-8000-000000000002"
legacy.execute("""
  INSERT INTO sync_conflicts(id,store_id,table_name,record_uuid,conflict_type,
    local_record_json,remote_record_json)
  VALUES (?,?,?,?,?,?,?)
""", (
    "a9000000-0000-4000-8000-000000000003", STORE, "categories", second_record, "DUPLICATE",
    '{"id":"%s","store_id":"%s"}' % (second_record, STORE),
    '{"id":"%s","store_id":"%s"}' % (second_record, STORE)
))
legacy.commit()
try:
    legacy.executescript(MIGRATION)
    raise AssertionError("Migration accepted duplicate pending conflicts in legacy data")
except sqlite3.IntegrityError:
    legacy.rollback()
assert "resolution_request_hash" not in {
    row[1] for row in legacy.execute("PRAGMA table_info(sync_conflicts)").fetchall()
}
assert legacy.execute("SELECT COUNT(*) FROM sync_conflicts WHERE resolution_status='PENDING'").fetchone()[0] == 2

print("PASS: SQLite Stage 6 conflict migration preserves rows, adds ACCEPT_DELETE/hash, enforces one pending target, and fails closed on legacy duplicates")
