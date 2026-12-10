# IOS2 — store

**Concepts covered.** SQLite through GRDB: a `v1_initial` migration that mirrors
`shared/schema.sql` column for column, a partial unique index (`WHERE deleted_at IS NULL AND
api_id <> ''`) that enforces “no duplicate live items” without blocking a tombstone, and a
`(status, deleted_at, modified_at)` index so filtering and sorting stay in SQL instead of Swift.
`ItemRepository` is an actor and the only writer: every content change updates `updated_at`,
sets `dirty = 1`, and leaves `modified_at` to the user-facing sort; deletes are tombstones and
re-adding a removed item resurrects the same row (§3). The caller's payload wins on re-add, so the
detail state follows it: a book goes back to `.pending` and is fetched again, instead of keeping a
`.complete` flag over a payload that no longer has its work/edition. GRDB tracks applied migrations
in `grdb_migrations`; `v1_initial` also stamps `PRAGMA user_version = 1`, the contract marker every
later migration must bump. Reads are scoped to one bucket through `ValueObservation`, bridged to
an `AsyncThrowingStream`: the observed region is the `item` table, so any write re-runs the query,
but GRDB drops unchanged values, so a write in “Finished” never re-emits “Not Started”; a database
error finishes the stream with that error instead of freezing the grid. Bucket reads skip and log
an unreadable row, while `allItems` (export) and single-id reads throw. “Delete all” is refused
while a conflict is staged; deleting one item is not, because the staged decision is applied
afterwards. `SettingsStore` is the other half of the phase: `@Observable`, `UserDefaults`-backed,
with the two independent filter ranges (`list`, `search`) and the last eight searches. Tests use
the shared merge payloads — never a copy — and an in-memory `DatabaseQueue`, so the whole suite
stays in the low seconds.

**Exercise.** In a scratch copy, drop `item_api_unique`, insert the same item twice through raw
SQL, then recreate the partial index. The second insert succeeds until the index is back; after
that, `swift test --filter Store` fails on the duplicate-row test. That is parity row 20 and
`docs/data-contract.md` §3 enforcing itself at the storage layer.
