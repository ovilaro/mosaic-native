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
    "coverURL":  "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/abc.jpg",
    "summary": "Cyberpunk 2077 is an open-world action-adventure RPG…",
    "storyInfo": [
      { "label": "Storyline", "value": "Night City…" }
    ],
    "itemInfo": [
      { "label": "Platforms", "value": "PC\nPlayStation 5\nXbox Series X|S" },
      { "label": "Genres",    "value": "Role-playing (RPG)\nShooter" }
    ]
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
    "coverURL": "https://covers.openlibrary.org/b/id/123456-L.jpg",
    "summary": "…",
    "storyInfo": [
      { "label": "Opening",        "value": "Three Rings for the Elven-kings…" },
      { "label": "First sentence", "value": "When Mr. Bilbo Baggins…" }
    ],
    "itemInfo": [
      { "label": "Publishers",        "value": "George Allen & Unwin" },
      { "label": "Format",            "value": "Hardcover" },
      { "label": "Contributors",      "value": "J. R. R. Tolkien (Author)" },
      { "label": "ISBN",              "value": "…" },
      { "label": "Original title",    "value": "The Lord of the Rings" },
      { "label": "First publication", "value": "1954" }
    ]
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
  descriptions, cover URLs, story sections and metadata rows from, so the grid and detail screen
  can never disagree and no screen re-walks the JSON. It has exactly seven members:
  `name`, `shortDesc`, `thumbURL`, `coverURL`, `summary`, `storyInfo`, `itemInfo`.
- `display.name` (books), `display.shortDesc`, `display.thumbURL`, `display.coverURL` and
  `display.summary` follow §1.1. `name` and `shortDesc` are never `null`; a missing cover and a
  missing summary are `null` and the UI shows the bundled placeholder / omits the section.
- The capitalised fallbacks in §1.1 (`"No title"`, `" (No release date)"`, …) are a deliberate
  deviation from the Flutter copy (which used `"no title"` and sometimes an empty string); they
  are contract, not a porting bug.

### 1.1 Display derivation

Computed at write time from the raw payloads, stored in `display`, and recomputed whenever the
payload changes (detail arrival, import, merge). Views never walk the JSON.

Two different objects are called an edition below. **The first edition** always means
`book.search.editions.docs[0]`, the first entry of the search document: it supplies the name, the
authors, the publication date and the cover. `book.edition` is the detail document fetched later
from `/books/{id}.json`; it supplies the publisher, format and contribution rows. A missing first
edition is not an error, and neither is a missing `book.edition`.

**Covers — games**

```
raw      = game.cover.url        // "//images.igdb.com/igdb/image/upload/t_thumb/abc.jpg"
full     = "https:" + raw
thumbURL = full.replaceFirst("thumb", "thumb_2x")
coverURL = full.replaceFirst("thumb", "cover_big_2x")
```

**Covers — books**, first match wins:

1. first edition `cover_i` → `https://covers.openlibrary.org/b/id/{cover_i}-S.jpg`
   (`-L.jpg` for cover)
2. first edition `key` OLID → `https://covers.openlibrary.org/b/olid/{olid}-S.jpg` / `-L.jpg`
   (strip the `/books/` prefix from the key)
3. otherwise `null` (including when there is no first edition, or it has neither field)

A **work OLID is not a cover id**: never build `/b/olid/{workOLID}`. Never append
`?default=false` — the UI shows the placeholder on failure instead.

**`shortDesc`**

- Games: `" {game_type.type}"` when present, then `" ({year})"` from `first_release_date`
  (unix **seconds**). Missing date → `" (No release date)"`; both missing → `"No release date"`.
- Books: each author as `" {author},"`, then `" ({date})"`. With a first edition, authors come
  from its `author_name` (there is no fallback to the search doc) and the date is its
  `publish_date[0]`; without one, authors and date come from the search doc's `author_name` and
  `first_publish_year`. A missing date → `" (No publication date)"`. Never force-unwrap.

**`summary`**

- Games: `game.summary` verbatim.
- Books: the work's `description`, unwrapped when the API returns `{ "type", "value" }` instead
  of a string; outer whitespace trimmed.
- Missing, empty, or whitespace-only → `null` (never `""`, never the literal `"null"`).

**`storyInfo`** — ordered list of `{ "label", "value" }` objects, never a map:

1. Games: `"Storyline"` from `game.storyline`.
2. Books: work excerpts in order; skip `excerpt` that is nil or whitespace-only. Label is the
   trimmed `comment`, or `"Excerpt"` when absent/empty. Repeated labels get `" 2"`, `" 3"`, …
3. Books: `"First sentence"` from `first_sentence.value` (an object, not a string).
4. Books: `"Subjects"` from the search doc's `subject`, comma-joined.

**`itemInfo`** — ordered list of `{ "label", "value" }` objects; only non-empty rows:

- Games: `Platforms`, `Game modes`, `Genres`, `Themes` (values newline-joined).
- `book.edition`: `Publishers` (comma-joined); one row per `contributors` entry (`role` → `name`,
  skipping entries without either); `Format`; `Contributors` (`contributions` comma-joined, where
  an entry may be a string or `{ "name" }`).
- Search doc: `ISBN` (the first edition's `isbn`, comma-joined), `Original title`, `First
  publication` (`first_publish_year`), `Pages` (`number_of_pages_median`), `Places`,
  `Characters`.

`name` uses the first edition's `title` plus `": "` and its `subtitle` when both exist, else the
edition title, else the search doc's `title`, else `"No title"`. Arrays that are absent, empty or
contain only null entries produce no row; a null member is skipped, never rendered as `"null"`.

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
- Re-adding a deleted item resurrects its row (same id) — it must not create a second row. Under
  sync, the re-add is a pending local change on a deleted row, so it meets the remote tombstone
  as a conflict (§5.1) rather than silently winning or losing.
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
```

Android mapping: `TEXT` → `String`, `REAL` → `Double`, `INTEGER` → `Long`/`Int` (Room uses
`rev: Long` and `dirty: Int`; no booleans — they break parity), `payload` as `String` (never a
`TypeConverter` object). Reads always filter `deleted_at IS NULL`. Every content write — add,
status change, refresh date, delete, import, detail arrival — sets `updated_at = now()` **and**
marks the row `dirty = 1`; pull-applied rows and merge outcomes set `dirty = 0`; a confirmed push
stamps the pushed rows with the rev from the response and clears their `dirty`. `sync_conflict`
is sync state and is never exported (§6).
Account-level sync state — the account id, the last synced `rev` (used as `since` and `baseRev`)
and the last sync time — belongs to the sync layer's device settings, never to `item`, and is
never exported.

---

## 5. Merge algorithm

Inputs: local rows (with `rev` and `dirty`), remote rows for the same `id`, and the remote `rev`
per row. Output: the merged row set, the payload to upload, and the conflict queue.

A row is a **conflict** when it is dirty locally (`dirty = 1`) **and** the remote row is newer
(`remote.rev > local.rev`, i.e. it changed since this device last synced). Conflicts are never
resolved automatically: the remote copy is staged in `sync_conflict` and waits for the user
(§5.1). Everything else is deterministic:

```
for each id in union(local, remote), in any order:
    if only local:
        keep the row; dirty = 1; include it in this upload
    if only remote:
        insert it: rev = remote.rev, dirty = 0, updated_at = remote.updated_at,
        api_id/category from remote.payload
    if both:
        if local.dirty and remote.rev > local.rev:
            stage the remote copy in sync_conflict (detected_at = now);
            keep the local row unchanged and exclude it from this upload   # user decides (§5.1)
        else:
            # rev never decreases on the server, so local.rev <= remote.rev here
            winner = (remote.rev > local.rev) ? remote : local
            if remote.deleted_at != nil and remote.rev >= local.rev:
                deleted_at = remote.deleted_at
                payload    = local.payload        # keep the real document; never copy a stub in
            elif local.deleted_at != nil and local.rev >= remote.rev:
                deleted_at = local.deleted_at
                payload    = local.payload
            else:
                deleted_at = winner.deleted_at    # nil: both sides live
                payload    = fillMissing(winner.payload, other.payload)  # never lose work
            status       = winner.status
            detail_state = winner.detail_state
            created_at   = min(local.created_at, remote.created_at)
            modified_at  = max(local.modified_at, remote.modified_at)
            updated_at   = max(local.updated_at, remote.updated_at)
            rev          = max(local.rev, remote.rev)
            dirty        = (winner is local) ? local.dirty : 0
            recompute display from payload when deleted_at == nil
            if dirty: include it in this upload
```

The output is three lists, each sorted by `id` (conflicts by `item_id`) so two clients can
compare them exactly: `rows` (the local table after the merge, all twelve columns of §4),
`upload` (one wire row per dirty row — `id`, `rev`, `updated_at`, `deleted_at`, `status`,
`created_at`, `modified_at`, `detail_state`, `payload` — where a tombstone carries the §5.2 stub
and `rev` is still the pre-push value; the server assigns the new rev), and `conflicts` (one
`{ item_id, remote_rev, remote }` per staged row, where `remote` is the decrypted remote wire
row). `detected_at` is detection time, not data, so it is never part of a fixture.

Rules:

1. **Server `rev` is the only automatic conflict authority.** It is assigned by the server per
   `id` and increases monotonically. Device clocks are never compared; `modified_at` exists for
   the user-facing sort order and for the dates shown in the conflict picker only.
2. **A dirty row meeting a newer remote row queues for a user decision** — including a remote
   tombstone, and including a re-add of a deleted item. It is neither merged nor dropped: the
   remote copy is staged, the local row keeps its changes, the row is excluded from the upload,
   and an unattended sync leaves it queued. *Keep local* leaves the row dirty so its next push
   wins; *keep remote* adopts the staged copy and clears `dirty`. This is the only path by which
   a local edit resurrects a deleted item, and the only exception to "the last writer wins".
3. **Tombstones win over clean local rows.** A device with no pending change adopts a remote
   deletion immediately; tombstones are kept until the sync service garbage-collects them. A
   deleted row uploads a **stub payload** (§5.2), never the full document. Tombstones are rows,
   but they consume neither quota: both the item and the byte quota count live rows only
   (`sync-service.md` §6–§7). The Settings danger zone ("Delete all items") is this rule applied
   to every live row — each gets `deleted_at = now`, `dirty = 1` — so with sync on it propagates
   to every device, and it is refused while conflict decisions are pending. Deleting **one** item
   is never refused: its staged decision stays in the queue and is applied to the row afterwards,
   including when the local side is now a tombstone. Only the bulk delete and key rotation wait.
4. **Payloads merge by filling nulls**: `fillMissing(base, donor)` keeps every non-null `base`
   value and takes `donor`'s value for each key that `base` is missing or holds as `null`; when
   both sides hold an object under the same key it recurses. Arrays and scalars are taken whole
   from `donor`, never element-merged. This is how a payload with `book.work`/`book.edition`
   enriches one without them; conflicting non-null values still follow the rev rule. It applies
   to live rows only: never call it for a tombstone, and never copy a stub into a live document.
5. **Deterministic convergence**: given the same inputs in any order, both devices must produce
   byte-identical rows — and the same staged conflict. Output lists are sorted (`rows`/`upload`
   by `id`, `conflicts` by `item_id`), so "identical" includes order. This is what the merge
   fixtures test.
6. **No field-level merge.** Two devices editing different fields of the same item still collide;
   the user picks one document in the conflict screen. Accepted for a personal collection;
   documented in the ADR.

### 5.1 The conflict picker

Both clients implement the same state machine; the data layer is proven by fixtures, the screen by
the phase tests.

- A conflict shows the item name and two dated options: **"This device — modified <date>"** and
  **"Other device — modified <date>"**; a delete conflict reads **"Deleted on other device —
  <date>"**. The dates are `modified_at` rendered for the user; they are never compared — `rev`
  already decided that a conflict exists.
- **Keep local**: clear the staged row and leave `dirty = 1`; the client pushes immediately and
  the new `rev` wins everywhere. A live row uploads its full payload; a locally deleted row
  uploads the §5.2 stub, so keeping the local delete propagates it. If the push cannot complete
  (offline), the next sync re-detects the conflict — a decision is final only once it reaches the
  server.
- **Keep remote**: replace the local row with the staged copy (`rev = remote.rev`, `dirty = 0`,
  `updated_at = remote.updated_at`, `deleted_at` as staged, `api_id`/`category` from the staged
  payload) and delete the staged row. An adopted tombstone keeps the local payload; the stub is a
  wire format only.
- Several conflicts queue at once: per-item choice plus **keep all local** / **keep all remote**.
- While a conflict is pending: the collection shows a banner and the affected card a badge, the
  sync settings screen lists the queue, and **key rotation and "Delete all items" are refused**
  ("resolve N conflicts first") so neither can silently push this device's versions.
- Unattended sync triggers (launch, foreground, debounced after a write, background work
  schedulers) never resolve a conflict; they only stage it. Only an explicit user choice opens
  the picker.
- Disconnecting from sync or deleting the account discards the queue: staged rows only ever matter
  to the account, and re-pairing re-detects any real conflict on the next pull.
- Joining or creating a **different** account — compare the stored account id — also resets every
  row to `rev = 0, dirty = 1`: those rows have never been synced to this account, so they upload
  as only-local rows, and any overlap with the account's existing items queues as ordinary
  conflicts (use "keep all"). Re-pairing the **same** account keeps `rev`/`dirty` untouched.
- Two devices adding the **same** item offline share the deterministic id and can differ only in
  the `created_at`/`modified_at` clocks, so they meet as a conflict (rule 2) — expected; "keep
  all" resolves a batch.

### 5.2 Tombstone uploads (stub payload)

A deleted item is uploaded as a **stub**, so tombstones cost a row and a few bytes, never a
document:

```json
{ "schemaVersion": 1, "category": "<same>", "apiId": "<same>",
  "game": null, "book": null,
  "display": { "name": "<last known name>", "shortDesc": "", "thumbURL": null,
               "coverURL": null, "summary": null, "storyInfo": [], "itemInfo": [] } }
```

The stub's **shape** is identical on both clients; `display.name` is whatever that device last
knew, so identical inputs produce byte-identical stubs (rule 5) and different payloads do not.
The local row keeps its real payload (resurrection stays useful); a winning or adopted tombstone
never copies the stub into a live document, and `fillMissing` applies to live rows only.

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

- Import **replaces the live collection with the file's live set**. It never merges: the user
  chose the file, so the file wins. The rules, applied in one transaction:

  | File row | Local row | Result |
  |---|---|---|
  | live | absent | insert, `rev = 0`, `dirty = 1` |
  | live | live | overwrite content, status and dates from the file, keep the local `rev`, `dirty = 1` |
  | live | tombstone | resurrect, `dirty = 1` |
  | tombstone | live | tombstone it — the file recorded a deletion |
  | tombstone | tombstone | apply the file's dates and payload, stay tombstoned, `dirty = 1` |
  | tombstone | absent | insert the tombstone |
  | absent | live | tombstone it — it is not in the chosen collection |
  | absent | tombstone | leave it; dropping a tombstone would resurrect the item on the next sync |

  Nothing is ever hard-deleted. Imported and overwritten rows take the file's `created_at` and
  `modified_at` so the shelf order matches the backup, and `updated_at = now()`. All four
  timestamps are stored as whole seconds — every write truncates sub-second precision — so an
  export stays readable and diffable and a re-import of the same file compares equal.
- Import is **all or nothing**. A wrong `format`, an unknown `schemaVersion`, an invalid payload,
  or an `id` that does not equal `UUIDv5(category, apiId)` (§3) refuses the **whole** file with a
  clear message and changes nothing. Partial imports are not reported because they do not exist.
- A locally dirty row is overwritten like any other: its unsynced edit is lost. The confirmation's
  *replaced* count is the only warning — the queue in §5.1 is for a remote change meeting a local
  edit, and a file the user chose outranks both.
- Device settings — theme, filters, sort, recent searches — are not collection data and are never
  in the file or touched by an import.
- Sync metadata is excluded: `rev`, `dirty` and the conflict queue are device state, not content.
  Rows touched by an import are `dirty = 1` so they upload on the next sync.
- Deleted items are exported (tombstones matter for a later merge) and the UI reports counts:
  "N items (M deleted)" for an export, added / replaced / removed for an import.
- An export needs at least one **live** item: an empty collection, or one that is only tombstones,
  is refused rather than written as a file that would wipe the collection it is imported into. A
  file with no live items is refused at import for the same reason: to a user, a collection with
  nothing on the shelf is empty. A file that has live items may — and should — also carry
  tombstones.
- The export **never contains the sync key** and cannot be used to join an existing account. It
  is data, not a credential; a device that has no paired device starts a fresh account and
  imports.
- The same file is accepted by iOS and Android. This is the migration path if a user never
  enables sync, and it is the reason the format and the replace rules live here and in
  `shared/fixtures/export/`.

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
shared/
├── schema.sql                        # §4, canonical DDL
├── item.schema.json                  # §1 envelope
├── scripts/verify_contract.py        # stdlib checks: JSON, ids, DDL, fixture shape/display
└── fixtures/
    ├── identity.json                 # UUIDv5 vectors, §3
    ├── api/
    │   ├── igdb-games.json           # real IGDB search response
    │   ├── ol-search.json            # real Open Library search response
    │   ├── ol-search-sparse.json     # same envelope, docs with absent arrays/editions
    │   ├── ol-work.json              # real work: description as a string
    │   ├── ol-work-description-object.json   # description as { type, value }
    │   ├── ol-edition.json           # real edition: contributors, no contributions
    │   ├── ol-edition-contributions-strings.json  # contributions as [String]
    │   └── ol-edition-contributions-objects.json  # contributions as [{ name }]
    ├── merge/
        ├── case-01-add-both-sides.json           # different ids added on each side → union, both upload
        ├── case-02-status-conflict.json          # dirty vs newer remote → staged, not merged
        ├── case-03-delete-vs-edit.json           # local edit, remote tombstone → staged
        ├── case-04-resurrect.json                # keep-local resolution of a delete conflict
        ├── case-05-payload-fill.json             # equal revs, local dirty → fill nulls, push
        ├── case-06-deterministic-order.json      # mixed union; input order must not matter
        ├── case-07-clean-vs-remote-change.json   # no pending change → remote applies, no picker
        ├── case-08-tombstone-stub.json           # a deleted row uploads the §5.2 stub
        ├── case-09-tombstone-wins.json           # clean vs newer remote tombstone → deletion applies
        └── case-10-keep-remote.json              # keep-remote adopts the tombstone, keeps local payload
    └── export/
        ├── collection.json             # 3 items (game, book, one tombstone), schemaVersion 1
        ├── replace-before.json         # local rows for the replace case: present, absent, tombstoned
        ├── replace-after.json          # expected live set after importing collection.json
        └── reject-bad-item.json        # one malformed item → the whole file is refused
```

The five `api/` files without a suffix are verbatim responses copied from `../mosaic`
(`lib/services/examples` and `test/fixtures`); only the search `q` was normalised. The other three
are the same shapes with one deliberate variation each, because both serializers must survive them
(`description`/`first_sentence` as object or string, `contributions` as strings or objects, absent
search arrays). None contains account, device or personal data.

### 8.1 Merge vector shape

Every `merge/*.json` file is one `{input, expected}` pair:

```json
{
  "case": "case-02-status-conflict",
  "description": "one line of intent",
  "orderIndependent": false,
  "local":  [ LocalRow, … ],
  "remote": [ WireRow, … ],
  "resolution": null,
  "expected": {
    "rows": [ LocalRow, … ],
    "upload": [ WireRow, … ],
    "conflicts": [ { "item_id": "…", "remote_rev": 4, "remote": WireRow } ]
  }
}
```

- **LocalRow** is exactly the twelve columns of §4, with `payload` as a JSON object (not a string
  inside a string, for readability). Use it for `local` and for `expected.rows`.
- **WireRow** is the decrypted remote row of `sync-service.md` §3.1: `id`, `rev`, `updated_at`,
  `deleted_at`, `status`, `created_at`, `modified_at`, `detail_state`, `payload`. The same shape is
  the `remote` input, the `upload` output and the staged `conflicts[].remote`.
- `resolution` is `null` or `{ "itemId": "…", "choice": "keepLocal" | "keepRemote" }`; when set,
  the client runs the merge and then applies §5.1 to that item. `rows`, `upload` and `conflicts`
  describe the post-resolution state, so `case-04` ends with an empty queue and a live upload,
  and `case-10` adopts a tombstone while keeping the local payload.
- Outputs are compared exactly and in order: `rows`/`upload` sorted by `id`, `conflicts` by
  `item_id`. When `orderIndependent` is `true`, the test reverses `local` and `remote` and expects
  the same output. `detected_at` is not in the vector (it is `now`).
- Every payload must validate against `item.schema.json`, except a tombstone's stub (§5.2), and
  every `display` object must equal §1.1 applied to its payload. `scripts/verify_contract.py`
  checks both, the ids, the DDL and the file shapes:

  ```bash
  python3 shared/scripts/verify_contract.py
  ```

Every client test suite loads these files, not hand-written copies. That is what prevents the
iOS and Android merges from diverging silently.

### 8.2 Export vectors

`export/` pins §6, including the replace rules:

- `collection.json` — a valid envelope with three live items (one game, two books) and one
  tombstone.
- `replace-before.json` — the local rows a replace starts from: a live row the file overwrites, a
  tombstone the file resurrects, a live row the file tombstones, and a live row the file lacks.
- `replace-after.json` — the expected local rows afterwards: the file's values win, the absent row
  is tombstoned, the local tombstone is resurrected, and nothing is hard-deleted.
- `reject-bad-item.json` — `collection.json` with one invalid `id`; an importer must refuse the
  whole file and leave the database unchanged.

A client is judged by importing `collection.json` over `replace-before.json` and comparing the
result with `replace-after.json` (sorted by `id`), then by importing `reject-bad-item.json` and
asserting a typed error and a no-op. The comparison ignores `updated_at` — it is the import's
`now` — and, for a row tombstoned because the file lacks it, the exact `deleted_at` (also `now`).
A row tombstoned by a file tombstone takes the file's `deleted_at`. Inserted rows are
`rev = 0, dirty = 1`; overwritten and resurrected rows **keep the local `rev`** and become
`dirty = 1`, so the next push uses the server's revision and does not stage a false conflict. An
`id` that does not equal `UUIDv5(category, apiId)` (§3) is a bad item, not a repair opportunity.

---

## 9. New-client checklist

A client is contract-compliant when:

- [ ] it produces the UUIDv5 ids in §3 and passes `identity.json`;
- [ ] it persists the exact tables and columns of §4 (`item` and `sync_conflict`) and filters
      tombstones on every read;
- [ ] it stores API objects verbatim and derives `display` at write time;
- [ ] it passes every `merge/*.json` vector, in both directions;
- [ ] it stages a conflict instead of merging it (dirty local vs newer remote) and resolves it
      only by an explicit user choice (`§5.1`);
- [ ] it uploads the §5.2 stub for tombstones;
- [ ] it resets `rev`/`dirty` on every row when joining a different account (§5.1);
- [ ] its export round-trips through import without data loss, and an import replaces the live
      set exactly (`export/*.json`);
- [ ] it never uses a device clock to decide a conflict (dates are display only);
- [ ] it treats `deleted_at` as a tombstone, never a hard delete, until a GC exists;
- [ ] it refuses an unknown `schemaVersion` with a clear message instead of crashing.
