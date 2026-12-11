# Mosaic Android — Implementation Plan

Native Android client for the same product as the iOS app: an offline-first catalog of games and
books, with optional encrypted sync. Same contract, same screens, **Material 3 Expressive**
instead of Liquid Glass.

Companion documents: [`data-contract.md`](data-contract.md) (must be honoured),
[`sync-service.md`](sync-service.md) (protocol), [`ios-plan.md`](ios-plan.md) (reference
implementation, phase-for-phase), [`architecture.md`](architecture.md), [`server-plan.md`](server-plan.md).
Cross-platform behaviour semantics are in §15; the "do not port" list is in
[`parity.md`](parity.md).

Status: ready to start. **AND0 has no dependency**; **AND1 waits for IOS0a** (`shared/schema.sql`,
payload schema and fixtures), not for the iOS implementation. After IOS0a, Android and iOS proceed in
parallel on separate machines and are kept honest by the shared fixtures.

Development hosts: macOS or Windows. The only machine-specific file is
`android/local.properties` (SDK path, gitignored); record it in `.machine/<hostname>.md`.

---

## 1. Scope and milestones

**In scope:** 4-tab app (Not Started / In Progress / Finished / Settings), masonry collection,
search over IGDB + Open Library, detail with status/refresh/share/delete, category filters, sort,
themes, export/import, Material 3 Expressive design, optional sync (M2).

**Out of scope:** tablets/foldables two-pane (single-pane v1, window-size-aware but not
master/detail), widgets, Wear, TV, KMP, localisation beyond English, accounts with credentials,
device lists, push.

| Milestone | Content | Definition of done |
|---|---|---|
| **M1 — offline app** | AND0–AND8 | internal track / APK installs, all screens usable offline, tests green |
| **M2 — sync** | AND9 | two devices (or one device + iOS) converge through the service |
| **M3 — Play** | store metadata, data-safety form, deletion URL | internal → closed → production track |

Canonical sequencing: `STATUS.md`. Short form: **IOS0a (contract) → {IOS0b ∥ AND0} → {IOS1 ∥ AND1} → AND2+ in parallel with IOS5–IOS7**
and with the server track. The tree split means the two mobile platforms can be built on two
machines at once without touching the same files.

---

## 2. Decisions (locked)

| Area | Decision | Notes |
|---|---|---|
| UI | **Jetpack Compose**, Material 3 **Expressive** | no Views, no XML layouts |
| Design | Mosaic palette by default; **optional** Material You toggle | default off keeps brand identity |
| DI | **Hilt** | `@HiltAndroidApp`, `@HiltViewModel`, constructor injection |
| Network | **Retrofit + OkHttp** + kotlinx.serialization | interceptors for headers, UA and error mapping |
| DB | **Room** | schema mirrors `shared/schema.sql`, `exportSchema = true` |
| Modules | `:core:model`, `:core:data`, `:core:network`, `:app` | dependency direction enforced below |
| Min / target SDK | **26 / 36**, compile 36 | Compose + edge-to-edge + predictive back |
| Toolchain | Gradle 9.5, AGP 9.3.1, Kotlin 2.4.20 | matches the sibling Flutter project's toolchain |
| Sync | offline first, client in **M2** | `NoopSync` until then |
| Conflicts | same queue + decision screen as iOS (`data-contract.md` §5.1); automatic cases by server `rev` | never auto-resolved |
| Package | `app.mosaic_native.android` | Android ids cannot use hyphens, so this is not character-identical to the iOS bundle id |
| Sharing | `FileProvider` + `ACTION_SEND` | covers as JPEG, text fallback |
| Fonts | Inter bundled in `res/font` | brand consistency; Motion Expressiveness comes from shape/motion |

---

## 3. Toolchain

- JDK 17 toolchain (`jvmToolchain(17)`), Gradle 9.5 wrapper, AGP 9.3.1, Kotlin 2.4.20.
- Version catalog `gradle/libs.versions.toml` — every dependency pinned, no `+`.
- KSP for Room and Hilt (not kapt).
- `minSdk 26`, `targetSdk 36`, `compileSdk 36`.
- Build types: `debug` (suffix `.debug`), `release` (minify + shrink, R8 rules for
  kotlinx.serialization and Retrofit interfaces), `benchmark` optional later.
- `local.properties` holds `igdbClientId`, `igdbClientSecret`, `openLibraryUserAgent`; Gradle
  injects them as `BuildConfig` fields. CI injects the same from repository secrets. Missing →
  build fails with a readable message (never a runtime crash, unlike the Flutter app).
- Android Studio's current version; `./gradlew` always, never a global Gradle.
- **Windows** is a first-class host: `local.properties` carries the SDK path, the wrapper comes
  from the repo, and nothing else is machine-specific.
- **Dev API**: the emulator reaches the host's loopback as `10.0.2.2`, so a debug build points at
  `http://10.0.2.2:8080` through the SSH tunnel to the dev host. That requires a **debug-only**
  `networkSecurityConfig` allowing cleartext to `10.0.2.2` and localhost; the release variant keeps
  cleartext disabled. Never ship the dev URL.

Commands:

```bash
./gradlew :app:assembleDebug
./gradlew testDebugUnitTest
./gradlew :app:lintDebug
./gradlew ktlintCheck detekt        # or the chosen lint pair
./gradlew :app:connectedDebugAndroidTest   # emulator only, not required on every PR
```

---

## 4. Modules and dependency rules

```
:app  ──►  :core:data  ──►  :core:model
  │            │
  │            └──►  :core:network  ──►  :core:model
  └──►  :core:network
```

Rules (enforced by a Gradle check or review):

1. `:core:model` depends on **nothing** (pure Kotlin + kotlinx.serialization). Same role as
   `MosaicCore/Models` on iOS.
2. `:core:network` knows DTOs and HTTP only; no Room, no Compose.
3. `:core:data` owns Room, the repository and the sync client; exposes **domain** models.
4. `:app` owns Compose, navigation, view models, theme, DI graph. No SQL, no HTTP.
5. No reverse dependencies; `:core:model` never imports Android SDK.

---

## 5. Data layer

### 5.1 Room schema (must mirror `shared/schema.sql`)

```kotlin
@Entity(
    tableName = "item",
    indices = [
        Index(value = ["category", "api_id"], unique = true, name = "item_api_unique"),
        Index(value = ["status", "deleted_at", "modified_at"], name = "item_bucket"),
        Index(value = ["updated_at"], name = "item_sync"),
    ],
)
data class ItemEntity(
    @PrimaryKey val id: String,                       // UUIDv5(category:apiId)
    @ColumnInfo(name = "api_id") val apiId: String,
    val category: String,                             // "game" | "book"
    val status: String,                               // "notStarted" | "inProgress" | "finished"
    @ColumnInfo(name = "created_at") val createdAt: Double,
    @ColumnInfo(name = "modified_at") val modifiedAt: Double,
    @ColumnInfo(name = "detail_state") val detailState: String,
    val payload: String,                              // canonical JSON envelope
    @ColumnInfo(name = "updated_at") val updatedAt: Double,
    @ColumnInfo(name = "deleted_at") val deletedAt: Double?,
    @ColumnInfo(name = "rev", defaultValue = "0")
    val rev: Long = 0,                                // last server rev seen for this row
    @ColumnInfo(name = "dirty", defaultValue = "0")
    val dirty: Int = 0,                               // 1 = local changes not yet pushed
)

@Entity(tableName = "sync_conflict")
data class SyncConflictEntity(
    @PrimaryKey @ColumnInfo(name = "item_id") val itemId: String,
    val remote: String,                               // decrypted remote row (clear fields + payload)
    @ColumnInfo(name = "remote_rev") val remoteRev: Long,
    @ColumnInfo(name = "detected_at") val detectedAt: Double,
)
```

**Documented deviation:** the contract's SQLite index is *partial* (`WHERE deleted_at IS NULL`);
Room cannot express partial indexes. A **full** unique index on `(category, api_id)` is used
instead, which is correct because tombstones keep the same deterministic id and are resurrected
rather than duplicated. Invariant: `apiId` is never empty (asserted in the repository and by a
test). Record this in `docs/adr/`.

- A dirty row meeting a newer remote row is staged in `sync_conflict`, never merged
  (`data-contract.md` §5.1); the decision screen applies the user's choice, and rotation is
  refused while any conflict is pending.
- `exportSchema = true`; schemas committed under `:core:data/schemas`.
- `rev` and `dirty` carry their SQL defaults via `@ColumnInfo(defaultValue = "0")`, so the
  exported Room schema matches `shared/schema.sql`.
- No `TypeConverter` for the core columns (they are already primitives). `Double?` maps to `REAL`
  NULL natively.
- Every read filters `deleted_at IS NULL`; every content write sets `updated_at = now()` and marks
  the row `dirty = 1` (`data-contract.md` §4).
- A schema test reads `PRAGMA table_info` on both tables (`item`, `sync_conflict`) and asserts
  column names/affinities against `shared/schema.sql`, so drift fails CI.

### 5.2 Queries

```sql
-- bucket
SELECT * FROM item
 WHERE status = :status AND deleted_at IS NULL
   AND category IN (:categories)
 ORDER BY CASE :order
            WHEN 'addedAsc'    THEN created_at
            WHEN 'addedDesc'   THEN created_at
            WHEN 'modifiedAsc' THEN modified_at
            WHEN 'modifiedDesc'THEN modified_at
          END ASC|DESC;
```

Prefer four explicit DAO methods over dynamic `CASE` ordering (Room cannot vary direction
dynamically); the repository picks one. Added set:

```sql
SELECT api_id, category FROM item WHERE deleted_at IS NULL;
```

loaded once per search page, intersected in memory — this is the batch fix for the Flutter N+1.

### 5.3 Deterministic ids

`UUIDv5(namespace, "$category:$apiId")` with the frozen namespace from `data-contract.md` §3.
Kotlin has no stdlib UUIDv5, so implement it once (~25 lines) with `MessageDigest("SHA-1")` over
namespace bytes + name bytes, then set version 5 and variant bits. **Test against
`shared/fixtures/identity.json`** — the same four vectors the iOS tests use.

### 5.4 Repository

`ItemRepository` interface in `:core:data`:

```
observeBucket(status, categories, order): Flow<List<Item>>
suspend fun get(id: String): Item?
suspend fun upsert(item: Item)
suspend fun setStatus(id, status)
suspend fun delete(id)                 // soft delete
suspend fun addedApiIds(category): Set<String>
suspend fun export(): CollectionExport
suspend fun import(file): ImportReport
```

Domain `Item` is an immutable data class with a decoded payload and a **precomputed display
snapshot**; never walk the JSON in a composable.

---

## 6. Networking

### 6.1 Clients

```kotlin
interface IgdbApi {
    @FormUrlEncoded @POST("https://id.twitch.tv/oauth2/token")
    suspend fun token(@Field("client_id") id: String, …): TokenDto

    @Headers("Content-Type: text/plain")
    @POST("https://api.igdb.com/v4/games")
    suspend fun games(@Header("Client-ID") clientId: String,
                      @Header("Authorization") bearer: String,
                      @Body apocalypse: String): List<IgdbGameDto>
}

interface OpenLibraryApi {
    @GET("https://openlibrary.org/search.json")
    suspend fun search(@Query("q") query: String, @Query("fields") fields: String,
                       @Query("limit") limit: Int, @Query("page") page: Int): SearchDto

    @GET("https://openlibrary.org/works/{id}.json")
    suspend fun work(@Path("id") olid: String): WorkDto

    @GET("https://openlibrary.org/books/{id}.json")
    suspend fun edition(@Path("id") olid: String): EditionDto
}
```

- One `OkHttpClient` with 10 s connect/read timeouts, a `User-Agent` interceptor for Open Library,
  and a logging interceptor **disabled in release** (`BuildConfig.DEBUG` only, `BASIC` level,
  never `BODY`).
- Token actor: `synchronized`/`Mutex`-guarded cache with `issued + expiresIn - 300 s`, one
  in-flight refresh, retry once on `401`.
- Rate limiters: IGDB 260 ms, Open Library 400 ms, both `Mutex` + `delay` (wait, never drop).
- Search term escaping: `\` → `\\`, `"` → `\"`, strip CR/LF; empty after sanitising → no request.
- Errors: map to `ApiResult<T>` (`Success`, `Network`, `Unauthorized`, `RateLimited(retryAfter)`,
  `Server(code)`, `Quota`). No exceptions escape to the view model.

### 6.2 Serialization traps (kotlinx)

`Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }`, plus:

| Field | Real shape | Handling |
|---|---|---|
| work `description`, edition `notes` | string **or** `{ "type", "value" }` | custom serializer for both |
| work `first_sentence`, `created`, `last_modified` | `{ "type", "value" }` | object, not string; `value` is ISO-8601 |
| edition `contributions` | `List<String>`, entries may be `{ "name": … }` | element serializer unwrapping the object |
| edition `contributors` | `[{ role, name }]`, effectively never populated | never the only contributor source; render `contributions` |
| edition `classifications`, `identifiers` | documents with undocumented keys | parse as `JsonObject`; keep out of the UI |
| search arrays (`author_name`, `subject`, `place`, `person`, `isbn`) | may be absent, not just empty | default `emptyList()`; `explicitNulls = false` |
| IGDB `first_release_date` | unix **seconds** | `Instant.ofEpochSecond` |
| IGDB `cover.url` | protocol-relative, size token `t_thumb` | prefix `https:`; replace `thumb` with `thumb_2x` / `cover_big_2x` |
| IGDB `game_type.type`, `themes[].name`, `platforms[].name` | nullable | never `!!`; omit the row when null |
| IGDB search response | bare JSON **array** | `List<IgdbGameDto>`, no envelope |

Notes:
- Store the raw envelope as text (`payload` column). A parser fix must never require a schema
  migration.
- **Ordering**: Kotlin `Map` does not preserve insertion order. Metadata is
  `List<Pair<String, String>>` (or `LabeledValue`), in the reference order (Storyline, excerpts
  with ` 2`/` 3` suffixes, First sentence, Subjects; then Platforms, Game modes, Genres, Themes,
  Publishers, contributors, Format, Contributors, ISBN, Original title, First publication, Pages,
  Places, Characters).
- Every serializer gets a fixture test from `shared/fixtures/api/`, including one case where a
  field flips type between two fixtures.

### 6.3 Search

```
queryFlow: MutableStateFlow<String>
    .map { it.trim() }
    .debounce(400)
    .distinctUntilChanged()
    .flatMapLatest { q -> if (q.isEmpty()) flowOf(SearchState.Idle) else search(q) }
```

`flatMapLatest` is the cancellation fix for the Flutter race. Inside `search`: run IGDB and Open
Library concurrently (`coroutineScope { async … }`), interleave `game, book, game, book…`, batch
the added-set, and expose per-source status for the UI banner. Paging: 50/page/source, appended by
"load more"; dedupe by `(category, apiId)`.

### 6.4 Upstream API gotchas

**IGDB**

- Auth: `POST https://id.twitch.tv/oauth2/token`, form body (`client_id`, `client_secret`,
  `grant_type=client_credentials`). Tokens last ~60 days: cache in memory + Keystore-backed store
  with expiry `issued + expires_in - 300 s`; refresh once on `401`.
- Search: `POST https://api.igdb.com/v4/games`, headers `Client-ID` + `Authorization: Bearer …`,
  APICalypse query **in the body** as plain text (not JSON) — hence the Retrofit
  `@Body String` + `Content-Type: text/plain`.
- Rate limit 4 req/s. **Wait, never drop** — the Flutter client returns an empty list instead.
- Escape `\` and `"`, strip CR/LF; a raw quote breaks the query.
- Fields used: `name, cover.url, first_release_date, game_modes.name, genres.name,
  platforms.name, summary, storyline, themes.name, game_type.type`.
- Paginate with `limit`/`offset` (Flutter hardcodes `limit 100`).
- Attribution: IGDB's terms require **"Powered by IGDB"** with a link — Settings → About.

**Open Library**

- Search: `GET /search.json?q=…&fields=…&limit=…&page=…`. `fields` is honoured **only** here.
- Detail: `GET /works/{id}.json` and `GET /books/{id}.json` ignore `fields`; send none.
- An `OL…M` id is an **edition**, never a work.
- Rate limits: **3 req/s** identified (User-Agent with app name + contact email), 1 req/s
  unidentified. Use 400 ms spacing (Flutter uses 250 ms, above the documented limit).
- Set `User-Agent` as an OkHttp interceptor/default header, not after the request is built.
- Covers: use the precedence in `data-contract.md` §1.1, computed once at write time. A failed
  load shows the bundled placeholder — never append `?default=false`, never build a URL from a
  work OLID.

---

## 7. Images

Coil 3 with an explicit target size (grid cell width in px), memory + disk cache, bundled
placeholder/error drawables, and `crossfade(120)`. Never load a full-resolution cover for a 2-inch
card. Cache lives in `cacheDir` (regenerable, excluded from backup).

---

## 8. UI

### 8.1 Design system

- `MosaicTheme` wraps `MaterialExpressiveTheme` with: brand colour scheme (light/dark) derived
  from the palette in `ios-plan.md` §9.2, `MotionScheme.expressive()`, expressive shapes (large
  corner radii on cards and sheets), Inter from `res/font`.
- **Dynamic colour**: Settings switch "Use system colours" → `dynamicLightColorScheme` /
  `dynamicDarkColorScheme`; default off. Persisted in DataStore.
- Theme mode White / Black / System → `forceLight` / `forceDark` / follow system.
- Type scale mirrors iOS: h1 32/700, h2 24/600, h3 18/500, body 16/400, secondary 14/400.
- If any expressive component is still experimental, `@OptIn` it and keep a stable fallback so a
  library update cannot break the build.

### 8.2 Shell

- `enableEdgeToEdge()`; `Scaffold` consumes insets; content scrolls under the bars.
- `NavigationBar` with four destinations, labels always visible (native Android behaviour — no
  toggle), icons from the Material Symbols set matching the Flutter original.
- `NavHost` with type-safe routes (`@Serializable` route classes), one back stack per tab via
  nested graphs; predictive back enabled (`android:enableOnBackInvokedCallback="true"`).
- Each status tab owns its FAB; Settings has none. FAB is correct on Android (the iOS plan
  deliberately uses a nav-bar `+` — that is platform divergence, not inconsistency).

### 8.3 Collection

- Expressive large/flexible top app bar with the status title; actions: sort menu (4 options,
  checked current), filter (badge/tint when active).
- `LazyVerticalStaggeredGrid` with `StaggeredGridCells.Fixed(ceil(width / 300))`; 2 columns on
  phones, 3 in landscape/large widths.
- Card: cover with true aspect ratio (2:3 placeholder), category ribbon top-right, name overlay on
  a scrim, 12 dp corner radius, 3 dp accent border when selected (tablet later).
- Empty bucket: illustration + "Nothing here yet" + "Add" button. Filtered-to-zero: distinct copy
  + "Clear filters".
- Bottom padding clears the FAB and the navigation bar.
- Retention banner above the grid when fewer than 30 days of inactivity remain.
- Conflict banner ("N items need your decision") above the grid while decisions are pending, with
  a badge on the affected cards.

### 8.4 Search

- Full-screen route with a Material 3 search bar (`SearchBar` / expressive variant), scopes
  All / Games / Books driven by the same preference keys as `FilterRange.search`.
- Rows: 60 dp thumb, title (2 lines), category icon + `shortDesc`, trailing add/delete icon
  button. Batch added-state.
- States: recents (last 8, DataStore), loading, results, per-source error banner with Retry,
  empty state, "load more" row.
- Add uses the tab's target status; Snackbar with Undo? **No** — the Flutter app deletes with a
  confirmation; keep confirmation for delete, silent success for add.

### 8.5 Detail

- Inline top bar with share action.
- `pending` → progress; `failed` → message + Retry; `complete` → content.
- Cover (max 260 dp), `shortDesc`, `SingleChoiceSegmentedButtonRow` for status, summary, story
  sections, metadata table, destructive delete.
- Metadata table: two columns 1:2, hairline dividers, 8 dp padding, order preserved
  (`List<Pair<String, String>>`, never `Map`).
- Share: `FileProvider` writes `Mosaic-<name>.jpg` (downsampled) + text; `Intent.ACTION_SEND`
  with `EXTRA_STREAM` and `ClipData`; text-only on download failure; never the literal "null".

### 8.6 Settings

Appearance (theme + dynamic colour), Sync (M2), About (version, IGDB attribution, Open Library,
AGPL, third-party licences, privacy), Data (export/import), Danger zone (delete all: tombstones
every live item here and on every synced device; refused while conflicts are pending).

### 8.7 Accessibility

TalkBack labels on covers ("Cover of X"), ribbons ("Game"/"Book"), all icon buttons; font scale
200 % verified; 48 dp targets; no colour-only state (filter active also has a badge).

---

## 9. Sync client (M2)

Same protocol as iOS; see `sync-service.md` §3–§4.

- Account creation is explicit, with the consent copy; account UUID shown with a copy button.
  Joining or creating a different account resets every row to `rev = 0, dirty = 1`
  (`data-contract.md` §5.1).
- Key in `EncryptedSharedPreferences` (Keystore-wrapped); never in DataStore plain, never logged.
- Crypto parameters (cipher, nonce, AAD, HKDF salt/info) are defined **once** in
  `sync-service.md` §3.1. Implement exactly that; do not restate or vary them here.
- Encrypt **at the sync boundary only**; Room keeps plaintext JSON for local use.
- Pairing: QR (ML Kit or ZXing) or `mosaic://pair` deep link, plus paste-code and reveal-key
  fallbacks. The secret `S` never leaves the device; only `sha256(S)` and the sealed box go to the
  server.
- Rotation: `PUT /v1/account/key` with the full re-encrypted set (6 MB); warn that other devices
  must re-pair, and refuse rotation while a conflict decision is pending (`data-contract.md`
  §5.1).
- Conflicts: the same queue and decision screen as iOS (`data-contract.md` §5.1) — banner,
  per-card badge, per-item dates, keep local / keep remote, "keep all". Unattended `WorkManager`
  runs never resolve a conflict, only stage it.
- Retention: 12 months, warning 30 days before; a `401` after GC reads "server copy deleted after
  inactivity", not "unauthorised".
- Triggers: app start, `ProcessLifecycleOwner` foreground, debounced 2 s after mutations.
  `WorkManager` (`NetworkType.CONNECTED`) best-effort; never blocks the UI.
- **Custom server URL** in Settings (empty = the official endpoint) makes self-hosting real. Debug
  builds default it to the tunnel endpoint; release builds never carry a dev URL.

---

## 10. Testing

| Layer | Tooling |
|---|---|
| Domain/ids/merge | JUnit 4 + Truth; `shared/fixtures/identity.json`, `merge/*.json` |
| Parsing | kotlinx fixtures from `shared/fixtures/api/` incl. object-vs-string cases |
| Room | in-memory DB, DAO tests, migration tests, schema-vs-contract PRAGMA test |
| Network | MockWebServer: headers, escaping, 401→refresh, 429, timeout, malformed JSON |
| Search | `runTest` + Turbine: debounce, cancellation (out-of-order responses), paging, added-set |
| Compose UI | Robolectric in CI (fast), one emulator smoke test locally |
| Sync | MockWebServer for protocol; one instrumentation test against `server/` in compose |
| Accessibility | TalkBack pass + font scale 200 % before M1 |

No screenshot-diff library in v1 (brittle); screenshots for the README are captured manually.

---

## 11. CI and release

`.github/workflows/android.yml` (paths `android/**`, `shared/**`):

1. JDK 17, Gradle cache, `./gradlew ktlintCheck detekt`.
2. `./gradlew testDebugUnitTest :app:lintDebug`.
3. `./gradlew :app:assembleDebug` (upload artifact).
4. On tag `android/v*`: `bundleRelease` (unsigned until a keystore exists), Play upload later.

Release hardening: R8 with keep rules for serialization/Retrofit; `res/xml/backup_rules.xml` and
`data_extraction_rules.xml` exclude the DB and the sync key; `allowBackup` decided in AND8; Play
Data Safety form declares encrypted user content, not linked to identity, plus the deletion URL.

---

## 12. Phases

Rules: one agent per phase, never two agents in one file; `:core:model` and the version catalog are
owned by the phase that creates them; no `git add/commit/push` unless asked; every phase ends with
green lint + unit tests.

### AND0 — Scaffold (½ day)

Gradle 9.5/AGP/Kotlin, version catalog, four modules, Hilt wiring, `MosaicTheme` (brand + dynamic
toggle stub), empty `NavHost`, CI workflow, `local.properties` → BuildConfig, `.gitignore` check,
placeholder app icon from the Flutter art, `shared/fixtures` exposed to tests through a Gradle
`sourceSets` `srcDir` (no checked-in copy).
The applicationId is `app.mosaic_native.android`: Android IDs allow only letters, digits and
underscores, so the iOS bundle id's hyphen cannot be reused verbatim.

**Accept:** `./gradlew :app:assembleDebug testDebugUnitTest lintDebug` green; app launches to an
empty shell with four tabs.

### AND1 — Models, DTOs, ids (1 day, after IOS0a)

Gate: `shared/schema.sql`, `shared/item.schema.json` and `shared/fixtures/*` exist. The contract —
not the iOS code — is what this phase implements; the fixtures prove the two clients agree.

Domain models, payload envelope, `DisplaySnapshot`, UUIDv5 + `identity.json`, DTOs + custom
serializers, fixtures.

**Accept:** all fixture tests green including the object-vs-string and mixed-contributions cases;
one test asserts every persisted item has a non-empty `apiId`.

### AND2 — Data (1 day)

Room entities/DAO/migrations, repository, soft delete + resurrection, added-set query, export/import
of the canonical envelope, schema-vs-contract test.

**Accept:** in-memory DAO tests for sort/filter/tombstone/resurrect; import replaces the live set
per `data-contract.md` §6 (absent rows tombstoned, invalid files refused whole) and reports counts.

### AND3 — Networking (1 day)

Retrofit clients, token cache with `401` retry, interceptors, rate limiters, escaping, error
mapping, image loader.

**Accept:** MockWebServer tests for headers/body/escaping/timeouts/429/malformed; no request drops
under rapid calls (rate limiter waits).

### AND4 — Shell and design system (½ day)

Navigation graphs, expressive bars, theme (brand + dynamic), typography, edge-to-edge, back
handling.

**Accept:** tab state survives switching; dark/light/system and dynamic colour both render; no
inset clipping on a cutout device profile.

### AND5 — Collection (1 day)

Staggered grid, cards, ribbon, sort menu, filter sheet, empty states, FAB, retention banner hook.

**Accept:** seeded UI test renders 500 items with the right order; sort/filter mutate the list;
VoiceOver/TalkBack labels present; font scale 200 % does not clip the overlay.

### AND6 — Search (1 day)

Search bar, scopes, rows, states, pagination, recents.

**Accept:** view-model tests for debounce/cancel/paging/partial failure; UI test adds and removes a
seeded result; out-of-order responses cannot overwrite a newer query.

### AND7 — Detail (1 day)

Detail screen, status control, story/metadata sections, share, delete.

**Accept:** pending/failed/retry/complete tests; share produces a readable URI (no
`FileUriExposedException`); delete pops and removes the row.

### AND8 — Settings, export/import, accessibility (½ day)

Full Settings, export/import, About, Danger zone, accessibility audit, retention copy.

**Accept:** export → import round-trip into a fresh DB restores counts and replaces the live set;
the shared `export/*.json` vectors pass; the danger zone tombstones every live row (no hard delete);
TalkBack pass; licence acknowledgements render; no hardcoded strings outside `strings.xml`; an
opt-in live API test (`@Tag("live")`, disabled by default) exercises the IGDB and Open Library calls
without CI secrets (parity row 27).

### AND9 — Sync client (M2, 1–2 days)

`SyncProvider`, crypto, Keystore, account screen, pairing, rotation, retention, background
worker, conflict queue and decision screen.

**Accept:** against local `server/`: create account, sync, pair second device via QR, rotate key,
delete account; GC `401` copy; offline changes converge; a two-device conflict is queued and
resolved by an explicit choice, and rotation and delete-all are refused while one is pending.

---

## 13. Learning notes

Every phase ends with a one-paragraph note in `docs/learning/<PHASE>.md` (concepts covered plus
one exercise), per `AGENTS.md` §9.

| Phase | Concepts | Exercise |
|---|---|---|
| AND0 | Gradle modules, version catalogs, KSP | add a dependency in the catalog and prove no duplicate versions |
| AND1 | kotlinx.serialization, custom serializers | write a serializer for "string or object" and test both |
| AND2 | Room, migrations, schema export | change a column, write the migration, verify with `MigrationTestHelper` |
| AND3 | OkHttp interceptors, coroutines, Mutex | reproduce the dropped-request bug, then prove the limiter fixes it |
| AND4 | Compose navigation, insets | run on a landscape cutout profile and fix every inset |
| AND5 | staggered grids, performance | profile 500 items with Layout Inspector, then fix recompositions |
| AND6 | flow operators | force out-of-order responses and prove `flatMapLatest` wins |
| AND7 | FileProvider, intents | share to a second app and to Files, verify permissions |
| AND8 | accessibility, DataStore | TalkBack-only pass; no touch |
| AND9 | crypto on Android, Keystore | rotate the key and prove old ciphertext fails to decrypt |

---

## 14. Risks and open items

| Risk | Mitigation |
|---|---|
| Expressive APIs still experimental | `@OptIn` + stable fallback; pin Compose via BOM |
| Room cannot express the partial index | full unique index + `apiId` non-empty invariant + documented deviation |
| Emulator unavailable in CI | Robolectric for UI tests; emulator job nightly/opt-in |
| Retrofit + `text/plain` IGDB body | explicit `@Body String` + `Content-Type` header, covered by MockWebServer |
| Play policy churn (target SDK, data safety) | target 36 now; keep the deletion URL and policy pages ready |
| Divergence from iOS behaviour | shared fixtures (identity, merge, API payloads) executed by both suites |

**Open:** keystore for signed releases, Play developer account, support alias/domain, whether
tablets get a master/detail layout (deferred), and the decision date for hosting policy (SER8–SER9).

---

## 15. Behaviour parity with the reference client

Easy to get subtly wrong when the same product is implemented twice:

| Behaviour | Agreed semantics | Flutter source of truth |
|---|---|---|
| Sort | one **global** `ItemOrder`, persists across tabs and relaunches | `Preferences.getItemOrder` |
| Filters | one Bool per **category × range** (`list`, `search`), shared across all three status tabs | `Preferences.getFilterEnabled` |
| Per-tab filters | the Flutter README claims per-tab settings; the code does not. Follow the code | `README.md` vs `preferences.dart` |
| Defaults | theme `device`, order `addedAsc`, all filters `true` | `preferences.dart` |
| Status change | sets `modified_at = now` | `updateItemStatus` |
| "Refresh date" | **not ported**: every content write already stamps `modified_at`; a manual action adds nothing (`ios-plan.md` §9.8) | `updateItemModifiedDate` |
| Adding from search | new item takes the tab's status; `created_at = modified_at = now` | `Search(targetStatus:)` |
| Delete | confirmation dialog, then remove from the collection (soft delete) | `deleteItemApiId` |
| Conflicts | dirty local vs newer remote → queued for a decision; automatic cases by server rev | `data-contract.md` §5.1 |
| Detail loading | books load work + edition on first open; Flutter attempts once, the new apps **retry** | `updateDetailInfoIfNeeded` |
| Search ordering | interleave game, book, game, book… | `mosaic_data.dart:81-93` |
| Empty results | explicit empty state (new apps; Flutter has none) | — |

## 16. Do not port these Flutter defects

The canonical list is [`parity.md`](parity.md): 27 rows, each with a platform-neutral requirement
and the Android phase that must satisfy it. Android's platform-specific acceptance (FileProvider,
edge-to-edge insets, predictive back, clipboard warning, bundled font, lazy rows) is in
`parity.md` §3.
