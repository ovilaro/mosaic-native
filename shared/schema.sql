-- Mosaic local schema, v1 (canonical).
--
-- The contract for this file is docs/data-contract.md §4. Both clients translate it:
-- GRDB/SQLite on iOS and Room on Android (with the documented full-index deviation in
-- docs/android-plan.md §5.1). Keep this file in step with the document; it is not generated.
--
-- Types: TEXT → String, REAL → Double (unix seconds, UTC), INTEGER → Long/Int.
-- Booleans are never stored: dirty is 0 or 1.

CREATE TABLE item (
    id            TEXT PRIMARY KEY NOT NULL,  -- UUIDv5, docs/data-contract.md §3
    api_id        TEXT NOT NULL DEFAULT '',
    category      TEXT NOT NULL,              -- 'game' | 'book'
    status        TEXT NOT NULL,              -- 'notStarted' | 'inProgress' | 'finished'
    created_at    REAL NOT NULL,              -- unix seconds, UTC
    modified_at   REAL NOT NULL,
    detail_state  TEXT NOT NULL,              -- 'complete' | 'pending' | 'failed'
    payload       TEXT NOT NULL,              -- JSON envelope, §1
    updated_at    REAL NOT NULL,              -- last local write
    deleted_at    REAL,                       -- tombstone (NULL = alive)
    rev           INTEGER NOT NULL DEFAULT 0, -- last server rev seen for this row; 0 = never synced
    dirty         INTEGER NOT NULL DEFAULT 0  -- 1 = local changes not yet pushed
);

CREATE UNIQUE INDEX item_api_unique ON item(category, api_id)
    WHERE deleted_at IS NULL AND api_id <> '';
CREATE INDEX item_bucket ON item(status, deleted_at, modified_at);
CREATE INDEX item_sync   ON item(updated_at);

-- Staged remote versions of items the user must decide about (§5.1). Sparse: usually empty.
CREATE TABLE sync_conflict (
    item_id      TEXT PRIMARY KEY NOT NULL,  -- references item(id)
    remote       TEXT NOT NULL,              -- decrypted remote row (clear fields + payload, §1)
    remote_rev   INTEGER NOT NULL,
    detected_at  REAL NOT NULL               -- unix seconds
);
