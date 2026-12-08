# Parity — Flutter behaviour and the defects not to reproduce

The original Flutter app (`../mosaic`) is the behavioural reference for flows, copy and data
semantics. **Except here.** Every row below is a defect in that app; a client that reproduces it has
not finished the port.

This list is canonical for both native clients. Each row states a platform-neutral requirement and
the phases that must satisfy it. A row counts as fixed only when the named phase has an automated
test (or an explicit manual QA step, where marked).

Phase IDs: `IOS*` iOS client, `AND*` Android client (see `STATUS.md`).

---

## 1. Defects

| # | Area | Flutter defect | Requirement (all clients) | iOS / Android |
|---|---|---|---|---|
| 1 | Search | `IgdbService.search` drops a request made <250 ms after the previous one and returns `[]` (`lib/services/igdb_service.dart:44-54`) | The rate limiter **waits**; a request immediately after another still returns results (test with an injected clock) | IOS3 / AND3 |
| 2 | Search | IGDB query built by interpolating the raw term, so a `"` breaks it (`igdb_service.dart:69`) | Escape `\` and `"`, strip CR/LF; test `Gravity Rush ""` and `a\b` | IOS3 / AND3 |
| 3 | Search | No cancellation or version guard; a slow older response overwrites a newer one | Generation guard plus real cancellation; two stubs answering out of order → the newest wins | IOS3, IOS6 / AND3, AND6 |
| 4 | Search | No pagination (IGDB `limit 100`, Open Library default) | 50 per page per source, "load more", dedupe by `(category, apiId)` | IOS3, IOS6 / AND3, AND6 |
| 5 | Search | N+1 `isApiIdAdded()` call per result (`mosaic_data.dart:95-97`) | One bulk added-set query per page | IOS6 / AND6 |
| 6 | Search | IGDB and Open Library queried sequentially (`mosaic_data.dart:61-79`) | Concurrent fan-out, results interleaved `game, book, …` | IOS3 / AND3 |
| 7 | Search | `ListView` built with an eager `for` (`search.dart:76-88`) | Lazy rows only | IOS6 / AND6 |
| 8 | Data | `notifyListeners()` on every step; `Consumer` wraps the `Scaffold` (`waterfall_items.dart:43`) | Observation scoped to the visible bucket; no global object rebuilds all tabs | IOS2, IOS5 / AND2, AND5 |
| 9 | Data | `getItemsWithStatus()` re-filters and re-sorts on every rebuild (`mosaic_data.dart:125-155`) | Filter and sort in the database, with indexes | IOS2 / AND2 |
| 10 | Data | Computed getters re-traverse nested payloads on every access (`item.dart:98-234`) | `display` snapshot computed at write time (`data-contract.md` §1.1) | IOS1 / AND1 |
| 11 | Data | Missing error handling in add/delete callers, init, read and share | Every async path has a typed error and a user-visible failure; log, never crash | IOS2, IOS3, IOS7 / AND2, AND3, AND7 |
| 12 | Detail | Retry impossible: the pending flag is cleared even on failure (`mosaic_data.dart:195-198`) | `detail_state` `pending` → `complete`, or `failed` with Retry; keep the flag until success | IOS7 / AND7 |
| 13 | Detail | Network I/O triggered from `build()` (`item_detail.dart:31-37`) | Load in `.task` / `LaunchedEffect`; no I/O during view construction | IOS7 / AND7 |
| 14 | Data | Force unwraps crash on unusual payloads (`gameType!.type!`, `info.name!`, `firstSentence.value!`, `contributor.role!`, `openLibraryBook.key!`, `coverBig!`) | No force-unwraps on payload data; malformed input renders a fallback | IOS1 / AND1 |
| 15 | Display | Metadata relies on Dart's insertion-ordered `Map` | Ordered pairs, never a map (`data-contract.md` §1.1) | IOS1 / AND1 |
| 16 | Display | Book covers fall back to a work OLID and append `?default=false` | Cover precedence per `data-contract.md` §1.1; a work OLID is never a cover id | IOS1 / AND1 |
| 17 | Detail | Share force-unwraps the cover, has no timeout, and interpolates `null` for a missing summary (`item_detail.dart:44-58`) | Share text omits empty fragments; image download with a 10 s timeout; text-only on failure | IOS7 / AND7 |
| 18 | Data | `Database.write` writes a new record twice (`database.dart:60-69`) | One insert, one write | IOS2 / AND2 |
| 19 | Data | `isAdded` is mutable state on the persisted model | Added-state derived from the store, never persisted | IOS2, IOS6 / AND2, AND6 |
| 20 | Data | No uniqueness constraint; the same item can be added twice | Unique `(category, apiId)` plus tombstone resurrection | IOS2 / AND2 |
| 21 | Search | Open Library throttled at 250 ms (4 req/s), above its 3 req/s identified limit | ≥ 400 ms spacing; `User-Agent` always sent | IOS3 / AND3 |
| 22 | Search | Token validity from a local clock; a `401` is never retried (`igdb_auth_result.dart:38`) | Expiry `issued + expires_in − 300`; cache securely; retry once on `401`, then fail cleanly | IOS3 / AND3 |
| 23 | Search | No per-source progress, retry, empty state or recent searches | Per-source progress, retry, real empty states, recent searches | IOS6 / AND6 |
| 24 | UI | Fixed type sizes; images and icons have no screen-reader labels | Scalable type; every image and icon labelled | IOS4–IOS8 / AND4–AND8 |
| 25 | UI | Floating button overlaps the last grid row | Content inset clears the navigation/FAB chrome | IOS5 / AND5 |
| 26 | Build | Font downloaded at runtime (`google_fonts`) | Font bundled; text renders offline | IOS0b / AND0 |
| 27 | Tests | API smoke checks live in a separate manual collection (`hurl/`) | Opt-in live API test, disabled by default, runs without CI secrets | IOS9 / AND8 |

---

## 2. iOS-specific acceptance

These are how the rows above are verified on iOS; they do not change the requirement.

- **Cancellation & concurrency** — `Task` cancellation plus a generation check in `SearchService`
  (rows 3, 6).
- **Localisation of errors** — `ContentUnavailableView` for empty states, inline banner for a
  failed source (rows 23, 11).
- **Type** — `.font(.custom(size:relativeTo:))` so Dynamic Type scales; no fixed sizes (row 24).
- **Sharing** — `Transferable` + `ShareLink`, text-only when the cover cannot be fetched (row 17).
- **Rate limiting** — a `RateLimiter` actor with an injectable clock, tested at the boundary
  (rows 1, 21).
- **Live API test** — an XCTest gated by `MOSAIC_LIVE_API=1` (row 27).

## 3. Android-specific acceptance

- **Sharing** — `FileProvider` with a `cache-path`, `FLAG_GRANT_READ_URI_PERMISSION` and a
  `ClipData` entry, or the receiver throws `SecurityException` (row 17).
- **Edge-to-edge** — mandatory at target 35+; handle `WindowInsets` or the grid slides under the
  system bars (row 25).
- **Predictive back** — `enableOnBackInvokedCallback` plus NavHost support; verify detail, search
  and the filter sheet (row 24).
- **Clipboard** — "copy sync key" warns that other apps may read the clipboard on older Android.
- **Font** — Inter bundled in `res/font`; no runtime download (row 26).
- **Lazy rows** — `LazyColumn`/`LazyVerticalStaggeredGrid`, never a `Column` inside a scroll
  (row 7).

---

## 4. Definition of fixed

A row is fixed when:

1. the behaviour is implemented as stated, and
2. the named phase's test suite contains a test that would fail if the defect were reintroduced,
   or the row is marked as a manual QA step in that plan's test section.

Parity is never a justification for shipping a known defect. If a requirement conflicts with the
Flutter behaviour, this document wins.
