-- Stage 6 SQLite upgrade: keep the local conflict queue compatible with the
-- server's audited ACCEPT_DELETE decision and request idempotency hash.
-- This migration changes schema only; it does not resolve or delete any conflict.

PRAGMA foreign_keys = OFF;
BEGIN IMMEDIATE;

CREATE TEMP TABLE _stage6_conflict_preflight (
  ok INTEGER NOT NULL CHECK (ok=1)
);

INSERT INTO _stage6_conflict_preflight(ok)
SELECT CASE
  WHEN EXISTS (
    SELECT 1 FROM sync_conflicts WHERE resolution_status IS NULL
  ) THEN 0
  WHEN EXISTS (
    SELECT 1
      FROM sync_conflicts
     WHERE resolution_status='PENDING'
     GROUP BY store_id,table_name,record_uuid
    HAVING count(*)>1
  ) THEN 0
  ELSE 1
END;

DROP TABLE _stage6_conflict_preflight;

CREATE TABLE sync_conflicts_new (
    id TEXT PRIMARY KEY CHECK(length(id) = 36),
    store_id TEXT NOT NULL CHECK(length(store_id) = 36),
    table_name TEXT NOT NULL,
    record_uuid TEXT NOT NULL CHECK(length(record_uuid) = 36),
    conflict_type TEXT NOT NULL CHECK(conflict_type IN ('INVENTORY', 'INVOICE', 'CUSTOMER_DEBT', 'SUPPLIER_DEBT', 'PRICE', 'DUPLICATE')),
    local_record_json TEXT NOT NULL,
    remote_record_json TEXT NOT NULL,
    resolution_status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(resolution_status IN ('PENDING','ACCEPT_LOCAL','ACCEPT_REMOTE','MERGE','ACCEPT_DELETE')),
    resolution_notes TEXT,
    resolved_by TEXT CHECK(length(resolved_by) = 36),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    resolved_at TEXT,
    resolution_request_hash TEXT
      CHECK (
        resolution_request_hash IS NULL
        OR (
          length(resolution_request_hash)=64
          AND resolution_request_hash NOT GLOB '*[^0-9a-f]*'
        )
      ),
    FOREIGN KEY (store_id) REFERENCES stores(id),
    FOREIGN KEY (resolved_by) REFERENCES users(id)
);

INSERT INTO sync_conflicts_new(
  id,store_id,table_name,record_uuid,conflict_type,
  local_record_json,remote_record_json,resolution_status,
  resolution_notes,resolved_by,created_at,resolved_at,resolution_request_hash
)
SELECT
  id,store_id,table_name,record_uuid,conflict_type,
  local_record_json,remote_record_json,resolution_status,
  resolution_notes,resolved_by,created_at,resolved_at,NULL
FROM sync_conflicts;

DROP TABLE sync_conflicts;
ALTER TABLE sync_conflicts_new RENAME TO sync_conflicts;

CREATE INDEX idx_conflicts_pending
  ON sync_conflicts(resolution_status)
  WHERE resolution_status='PENDING';

CREATE UNIQUE INDEX uq_sync_conflicts_one_pending_target
  ON sync_conflicts(store_id,table_name,record_uuid)
  WHERE resolution_status='PENDING';

CREATE TRIGGER trg_sync_conflicts_resolved_at
AFTER UPDATE ON sync_conflicts FOR EACH ROW
WHEN NEW.resolution_status != OLD.resolution_status
 AND NEW.resolved_at IS OLD.resolved_at
BEGIN
  UPDATE sync_conflicts
     SET resolved_at = strftime('%Y-%m-%d %H:%M:%f', 'now')
   WHERE id = OLD.id;
END;

COMMIT;
PRAGMA foreign_keys = ON;
