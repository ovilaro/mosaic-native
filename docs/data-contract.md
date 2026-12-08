# Mosaic — Data Contract (v1)

The contract every client and the service must honour. If iOS and Android disagree with this
document, the document wins. Changes are made here first, in `shared/`, with the fixtures
updated in the same commit.

---

## 1. Canonical payload envelope

One self-contained JSON document per item. Stored as a `TEXT` column locally, encrypted and
stored as bytes on the server, and expanded to an object in exports.

```json
{
  "schemaVersion": 1,
  "category": "game",
  "apiId": "1234",
  "game": { "...IGDB game object verbatim..." : null },
  "book": null,
  "display": {
    "name": "Cyberpunk 2077",
    "shortDesc": " Main Game (2020)",
    "thumbURL":  "https://images.igdb.com/igdb/image/upload/t_thumb_2x/abc.jpg",
    "coverURL":  "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/abc.jpg"
  }
}
```

```json
{
  "schemaVersion": 1,
  "category": "book",
  "apiId": "/works/OL27448W",
  "game": null,
  "book": {
    "search":  { "key": "/works/OL27448W", "title": "The Lord of the Rings",
                 "author_name": ["J. R. R. Tolkien"], "first_publish_year": 1954,
                 "editions": { "docs": [ { "key": "/books/OL7353617M", "title": "…",
                                           "cover_i": 123456, "isbn": ["…"] } ] } },
    "work":    { "description": "…", "first_sentence": { "type": "/type/text", "value": "…" },
                 "excerpts": [ { "comment": "Opening", "excerpt": "…" } ] },
    "edition": { "publishers": ["George Allen & Unwin"],
                 "contributions": ["J. R. R. Tolkien (Author)"],
                 "physical_format": "Hardcover", "number_of_pages": 1178,
                 "isbn_10": ["…"], "isbn_13": ["…"] }
  },
  "display": {
    "name": "The Lord of the Rings",
    "shortDesc": " J. R. R. Tolkien, (1954)",
    "thumbURL": "https://covers.openlibrary.org/b/id/123456-S.jpg",
    "coverURL": "https://covers.openlibrary.org/b/id/123456-L.jpg"
  }
}
```

Rules:

- `game` and `book` are mutually exclusive; the other is always `null` (never absent).
- `book.search`, `book.work`, `book.edition` are nullable individually (work/edition arrive
  later). `book.search` is never `null`.
- API objects are stored **verbatim**; do not rename, prune or normalise fields. Unknown future
  fields survive because of this.
- The payload is **content only**. Account identity, the sync key, pairing material and server
  metadata live outside it and must never be embedded in an item.
- `display` is **derived and duplicated** at write time: it is the only place the UI reads names,
  descriptions and cover URLs from, so the grid and detail screen can never disagree and no
  screen re-walks the JSON.
- `display.name` (books): first edition's `title` + `": "` + `subtitle` when both exist, else the
  edition `title`, else the search doc's `title`, else `"No title"`.
- `display.shortDesc`, `display.thumbURL` and `display.coverURL` follow §1.1. The strings are
  never `null`; a missing cover is `null` and the UI shows the bundled placeholder.

### 1.1 Display derivation

Computed at write time from the raw payloads, stored in `display`, and recomputed whenever the
payload changes (detail arrival, import, merge). Views never walk the JSON.

**Covers — games**

```
raw      = game.cover.url        // "//images.igdb.com/igdb/image/upload/t_thumb/abc.jpg"
full     = "https:" + raw
thumbURL = full.replaceFirst("thumb", "thumb_2x")
coverURL = full.replaceFirst("thumb", "cover_big_2x")
```

**Covers — books**, first match wins:

1. edition `cover_i` → `https://covers.openlibrary.org/b/id/{cover_i}-S.jpg` (`-L.jpg` for cover)
2. edition `key` OLID → `https://covers.openlibrary.org/b/olid/{olid}-S.jpg` / `-L.jpg`
   (strip `/books/` from the key)
3. otherwise `null`

A **work OLID is not a cover id**: never build `/b/olid/{workOLID}`. Never append
`?default=false` — the UI shows the placeholder on failure instead.

**`shortDesc`**

- Games: `" {game_type.type}"` when present, then `" ({year})"` from `first_release_date`
  (unix **seconds**). Missing date → `" (No release date)"`; both missing → `"No release date"`.
- Books: each author as `" {author},"`, then `" ({date})"` using the first edition's
  `publish_date[0]` when editions exist, else the search doc's `first_publish_year`; missing →
  `" (No publication date)"`. Never force-unwrap.

**`storyInfo`** — ordered list, never a map:

1. Games: `"Storyline"` from `game.storyline`.
2. Books: work excerpts in order; skip `excerpt` that is nil or whitespace-only. Label is the
   trimmed `comment`, or `"Excerpt"` when absent/empty. Repeated labels get `" 2"`, `" 3"`, …
3. Books: `"First sentence"` from `first_sentence.value` (an object, not a string).
4. Books: `"Subjects"` from the search doc's `subject`, comma-joined.

**`itemInfo`** — ordered list; only non-empty rows:

- Games: `Platforms`, `Game modes`, `Genres`, `Themes` (values newline-joined).
- Edition: `Publishers` (comma-joined); one row per `contributors` entry (`role` → `name`);
  `Format`; `Contributors` (`contributions` comma-joined).
- Search doc: `ISBN` (edition `isbn`, comma-joined), `Original title`, `First publication`,
  `Pages` (`number_of_pages_median`), `Places`, `Characters`.

---

## 2. Enumerations

Values are **lower camelCase identifiers identical to the Flutter enums**. They are stored in
`TEXT` columns and in JSON; never ordinals, never SCREAMING_CASE.

| Enum | Values | Display strings |
|---|---|---|
| `category` | `game`, `book` | Games / Books |
| `status` | `notStarted`, `inProgress`, `finished` | Not Started / In Progress / Finished |
| `detailState` | `pending`, `complete`, `failed` | — (UI state only) |
| `itemOrder` (settings) | `addedAsc`, `addedDesc`, `modifiedAsc`, `modifiedDesc` | Sort by date added/modified, ascending/descending |
| `themePreference` (settings) | `white`, `black`, `device` | White / Black / System |

Settings are device-local. They are never synced and never exported except as export metadata.

---

## 3. Identity

`id` is deterministic, not random:

```
MOSAIC_NAMESPACE = b1e7a4c2-6f3d-4a58-9c0e-7d2b5f8a1c93   (frozen forever)
name             = "<category>:<apiId>"                  (UTF-8)
id               = UUIDv5(MOSAIC_NAMESPACE, name)          (RFC 4122, SHA-1)
```

Test vectors (`shared/fixtures/identity.json`):

| name | id |
|---|---|
| `game:1234` | `fafe8b42-a4cd-5f79-931d-bb5bd71e2732` |
| `game:1029` | `ba9547d0-494d-522e-9592-e991a4f6b58e` |
| `book:/works/OL27448W` | `6ab93668-6f5e-53f6-92a6-4d58bded0ae0` |
| `book:/works/OL893415W` | `9194136a-e860-5740-848f-b219d9b29fca` |

Why: two devices adding the same item offline must converge on the same key, and the server must
be able to upsert without a reconciliation queue. Consequences:

- `(category, apiId)` is unique among live rows; deterministic ids make that redundant but keep
  the index as a safety net.
- Re-adding a deleted item resurrects its row (same id) — it must not create a second row.
- An item with an empty `apiId` may use a random UUIDv4; the UI never creates one, and a test
  asserts that every persisted item has a non-empty `apiId`.

---

## 4. Local schema (SQLite / GRDB, and Room)

`shared/schema.sql` is the canonical text. Room mirrors it; deviations require an ADR.

```sql
CREATE TABLE item (
    id            TEXT PRIMARY KEY NOT NULL,  -- UUIDv5, §3
    api_id        TEXT NOT NULL DEFAULT '',
    category      TEXT NOT NULL,              -- 'game' | 'book'
    status        TEXT NOT NULL,              -- 'notStarted' | 'inProgress' | 'finished'
    created_at    REAL NOT NULL,              -- unix seconds, UTC
    modified_at   REAL NOT NULL,
    detail_state  TEXT NOT NULL,              -- 'complete' | 'pending' | 'failed'
    payload       TEXT NOT NULL,              -- JSON envelope, §1
    updated_at    REAL NOT NULL,              -- last local write (sync metadata)
    deleted_at    REAL                        -- tombstone (NULL = alive)
);

CREATE UNIQUE INDEX item_api_unique ON item(category, api_id)
    WHERE deleted_at IS NULL AND api_id <> '';
CREATE INDEX item_bucket ON item(status, deleted_at, modified_at);
CREATE INDEX item_sync   ON item(updated_at);
```

Android mapping: `TEXT` → `String`, `REAL` → `Double`, no booleans (they break parity), `payload`
as `String` (never a `TypeConverter` object). Reads always filter `deleted_at IS NULL`; writes
always set `updated_at = now`.

---

## 5. Merge algorithm

Inputs: local rows, remote rows for the same `sync_id`, and the remote `rev` per row. Output: the
merged row set and the payload to upload.

```
for each id in union(local, remote):
    if only local   → keep (upload)
    if only remote  → insert (download)
    if both:
        winner = row with the higher `rev`, where local unsynced rows use rev = 0
        if remote.deleted_at != nil and remote.rev >= local.rev → tombstone wins
        elif local.deleted_at != nil and local.rev >= remote.rev → keep tombstone
        else                                   → winner's status/dates
        payload = fillMissing(winner.payload, other.payload)   # never lose work/edition data
        created_at = min(local.created_at, remote.created_at)
        modified_at = max(local.modified_at, remote.modified_at)
        recompute display from payload
```

Rules:

1. **Server `rev` is the only conflict authority.** It is assigned by the server per `sync_id`
   and increases monotonically. Device clocks are never compared; `modified_at` exists for the
   user-facing sort order only.
2. **Tombstones win over older edits**, and are kept indefinitely until the sync service garbage
   collects them. A *strictly newer* local edit resurrects the item — this is deliberate and
   must be tested on both platforms.
3. **Payloads merge by filling nulls**: if one side has `book.work`/`book.edition` and the other
   does not, the richer payload wins for those subtrees; conflicting non-null values follow the
   rev rule.
4. **Deterministic convergence**: given the same inputs in any order, both devices must produce
   byte-identical rows. This is what the merge fixtures test.
5. **No field-level merge.** Two devices editing different fields of the same item: one document
   wins. Accepted for a personal collection; documented in the ADR.

Worked cases live in `shared/fixtures/merge/` as `{input, expected}` pairs, one per rule above.

---

## 6. Export / import

A single JSON file, human-readable, used for backup and platform migration:

```json
{
  "format": "mosaic-collection",
  "schemaVersion": 1,
  "exportedAt": "2026-12-08T18:00:00Z",
  "items": [
    {
      "id": "fafe8b42-a4cd-5f79-931d-bb5bd71e2732",
      "status": "notStarted",
      "createdAt": 1765219200.0,
      "modifiedAt": 1765219200.0,
      "detailState": "complete",
      "deletedAt": null,
      "payload": { "schemaVersion": 1, "category": "game", "apiId": "1234", "...": "object, not string" }
    }
  ]
}
```

- Import is **additive**: existing ids are skipped, not overwritten; unknown `schemaVersion`
  refuses with a clear message; malformed items are skipped and counted.
- Deleted items are exported (tombstones matter for a later merge) but the UI reports
  "N items (M deleted)".
- The export **never contains the sync key** and cannot be used to join an existing account. It
  is data, not a credential; a device that has no paired device starts a fresh account and
  imports.
- The same file is accepted by iOS and Android. This is the migration path if a user never
  enables sync.

---

## 7. Versioning policy

| Artifact | Version | Policy |
|---|---|---|
| `payload.schemaVersion` | integer | additive changes do not bump; a breaking change bumps and readers accept N and N-1 for one release |
| Export `schemaVersion` | integer | same |
| Sync API | URL path `/v1` | frozen once shipped; additive fields only; deprecation announced in `CHANGELOG` |
| Local DB | `PRAGMA user_version` / Room version | forward-only migrations, each with a name and a test |
| Account ID | server-assigned UUID | stable across key rotation; not part of the payload |
| Display snapshot | derived, stored in the payload | recompute on write; never hand-edited |
| Server DB | `migrations/NNNN_*.sql` | forward-only, applied by a one-shot job before rollout |

---

## 8. Fixtures

```
shared/fixtures/
├── identity.json          # UUIDv5 vectors, §3
├── api/
│   ├── igdb-games.json    # real IGDB search response (from ../../mosaic/lib/services/examples/)
│   ├── ol-search.json
│   ├── ol-work.json
│   └── ol-edition.json
└── merge/
    ├── case-01-add-both-sides.json
    ├── case-02-status-conflict.json
    ├── case-03-delete-vs-edit.json
    ├── case-04-resurrect.json
    ├── case-05-payload-fill.json
    └── case-06-deterministic-order.json
```

Every client test suite loads these files, not hand-written copies. That is what prevents the
iOS and Android merges from diverging silently.

---

## 9. New-client checklist

A client is contract-compliant when:

- [ ] it produces the UUIDv5 ids in §3 and passes `identity.json`;
- [ ] it persists the exact columns of §4 and filters tombstones on every read;
- [ ] it stores API objects verbatim and derives `display` at write time;
- [ ] it passes every `merge/*.json` vector, in both directions;
- [ ] its export round-trips through import without data loss;
- [ ] it never trusts a device clock for conflict resolution;
- [ ] it treats `deleted_at` as a tombstone, never a hard delete, until a GC exists;
- [ ] it handles an unknown `schemaVersion` without crashing.
