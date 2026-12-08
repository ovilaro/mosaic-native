# Mosaic iOS — Native Port Plan

Source app: `../mosaic` (Flutter, ~3.9k lines of Dart, AGPL-3.0).
Target repo: this monorepo — **one repository** holding the two native
apps (`ios/`, `android/`), the sync service (`server/`), the shared contract (`shared/`) and the
docs (`docs/`). Created 2026-12-08; the root `.env` exists and its three values were verified
real, not placeholders.

Current phase and next action: `docs/STATUS.md`. Machine tool state: `.machine/<hostname>.md`
(gitignored; template in `docs/machine-setup.example.md`).

Companion specs: `docs/architecture.md` (system overview, ADR index), `docs/data-contract.md`
(payload, DDL, identity, merge rules), `docs/sync-service.md` (server + protocol),
`docs/server-plan.md` (server build order), `docs/android-plan.md` (the sibling client).

This document is the implementation brief for the **iOS half**. It is written so each phase can
be handed to a subagent without extra context.

---

## 1. Verdict: SwiftUI, with no UIKit screen code

**Use SwiftUI as the only UI framework. Do not build a UIKit app and do not mix UIKit view
controllers into screens.** Contingency below.

Why SwiftUI wins for *this* app:

| Flutter concept in the source app | SwiftUI replacement | Risk |
|---|---|---|
| `Scaffold` + `AppBar` + `FloatingActionButton` | `NavigationStack` + `.toolbar` (no FAB — see §9) | none |
| `Consumer<MosaicData>` / `ChangeNotifier` | `@Observable` models + GRDB `ValueObservation` | none |
| `WaterfallFlow` (masonry) | custom `Layout` (`MasonryLayout`, iOS 16+) | low — ~80 lines |
| `Hero` cover transition | default push + `.navigationTransition(.zoom)` (iOS 18+) | none |
| `SegmentedButton` | `Picker(...).pickerStyle(.segmented)` | none |
| `showModalBottomSheet` | `.sheet` + `.presentationDetents` / `.confirmationDialog` | none |
| `share_plus` + `XFile` | `ShareLink` + `Transferable` | none |
| `CachedNetworkImage` | `URLCache` + `ImageIO` downsampling view | low |
| `google_fonts` (runtime download) | bundled Inter + `Font.custom(_:size:relativeTo:)` | none |
| `SharedPreferences` | `UserDefaults` / `@AppStorage` | none |
| `LazyIndexedStack` | `TabView` (keeps tab state natively) | none |
| `Provider` DI | one `AppEnvironment` injected with `.environment` | none |

UIKit is unnecessary here: there is no collection-view-heavy screen that SwiftUI cannot
handle at this data volume (hundreds of items), and `ShareLink`, `PhotosPicker`-free share,
sheets, dialogs, segmented controls and the tab bar are all first-party SwiftUI, and iOS 26
adds Liquid Glass as a first-class surface (no custom blur code to maintain).

**Contingency (documented, not planned):** if a profile on a real device shows the masonry
grid dropping frames with a large collection (>1000 items), replace *only* the grid body with
a `UICollectionViewCompositionalLayout` wrapper via `UIViewRepresentable`. Nothing else
changes because the grid is one leaf view (`CollectionGridView`).

---

## 2. Decisions (locked)

| Area | Decision | Notes |
|---|---|---|
| Repo | **monorepo** `mosaic-native`: `ios/`, `android/`, `server/`, `shared/`, `docs/` | §4.1 |
| Backend | **TypeScript + Fastify + Zod + Postgres** (`pg`, no ORM), Compose, TLS at the tunnel edge | `docs/sync-service.md` |
| Sync / account model | **optional anonymous account** (no email/password): account UUID + sync key, encrypted client-side; the app works fully offline without it | `docs/sync-service.md` §4, §5.5 |
| Pairing | QR blind mailbox (secret only in the QR), plus paste-code and reveal-key fallbacks | `docs/sync-service.md` §3.3 |
| Revocation | **no device list**; rotate the sync key (other devices re-pair) | `docs/sync-service.md` §3.2 |
| Retention | server copy deleted after **12 months idle**, warned at 11 months and at creation | `docs/sync-service.md` §4 |
| Export | data only — **never** the sync key | §9.7 |
| Distribution | public App Store (Android later); privacy manifest, deletion paths, AGPL publication | `docs/architecture.md` |
| Production host class | 2 vCPU, 4–8 GB RAM, SSD — an economical VPS, chosen at SER8–SER9 | k6 + Prometheus budgets |
| Environments | **dev** on the private dev host via SSH tunnel; **prod** on the VPS | `architecture.md` §3 |
| UI framework | SwiftUI only | §1 |
| Minimum iOS | **26.0** | unlocks Liquid Glass; one visual path instead of two |
| Design language | **Liquid Glass** on chrome and controls only; solid surfaces for content | §9 |
| Language mode | Swift 6 (`SWIFT_VERSION = 6.0`, complete concurrency) | core package is `Sendable` value types + one actor |
| Devices | **iPhone only** (`TARGETED_DEVICE_FAMILY = 1`) | no iPad two-pane in v1; iPad runs in compatibility mode |
| Persistence | **GRDB (SQLite)** with a canonical JSON payload column | see §5; chosen over SwiftData for Android parity |
| Credentials | build-time generated `Secrets.swift` from `.env` | gitignored, template committed |
| Nav-label toggle | **dropped** | native tab bar always labels; replaces the Flutter setting |
| UI fidelity | platform-native expression, shared IA: Liquid Glass on iOS, Material 3 Expressive on Android | deviations in §9.8 |
| Bundle ID | `com.vegetals.mosaic` | matches the Flutter `package_rename_config`; change only if you want a new App Store record |
| App name | `Mosaic` | |
| Licence | AGPL-3.0, `LICENSE` copied verbatim | required: it is a derivative work |
| Localisation | English only, but all strings in one `Strings.swift` | keeps a later String Catalog migration cheap |

---

## 3. Scope

### 3.1 In scope (parity + fixes)

- 4-tab app: Not Started, In Progress, Finished, Settings.
- Masonry cover grid per status, category ribbon, name overlay, sort, category filters.
- Search across IGDB (games) and Open Library (books), add/remove results into the current status.
- Item detail: cover, short description, status change, "refresh date" action, summary,
  story/excerpt sections, metadata table, share, delete.
- Settings: theme (White / Black / System), About/attribution, export & import collection.
- Optional sync (IOS10): create an anonymous account, pair devices by QR, rotate the key, delete
  the server copy. The app is fully usable without ever touching it.
- Offline-first local collection; network only for search/detail/images.
- Dark/light themes matching the existing palette.
- All fixes listed in §8 (the Flutter backlog must not be re-introduced).

### 3.2 Explicitly out of scope (v1)

- **Personal accounts, profiles, sharing.** Sync accounts are anonymous (no email, password or
  name); they exist only to group the user's encrypted copies on the server.
- Automatic multi-device sync as part of the app's first nine phases. The service is specced in
  `docs/sync-service.md` and wired in IOS10, but nothing in IOS0a–IOS9 depends on it.
- iPad/landscape two-pane layout (iPhone only; Flutter's ≥900pt mode is reference material).
- Hero/zoom animation (allowed as optional polish in IOS8, never a blocker).
- Widgets, App Intents, Spotlight, Handoff, notifications.
- Localisation beyond English.
- Android, macOS, web.

---

## 4. Repository & tooling

### 4.1 Layout (monorepo)

```
mosaic-native/
├── .env                             # gitignored — ALREADY PRESENT, verified real values
├── .env.example                     # committed template (no secrets)
├── .gitignore                       # both platforms + secrets + build output
├── LICENSE                          # AGPL-3.0, copied from ../mosaic/LICENSE
├── README.md                        # monorepo overview, how to build each app
├── AGENTS.md                        # agent rules at the root; platform notes link here
├── docs/
│   ├── architecture.md              # system overview, ADR index, non-goals
│   ├── data-contract.md             # payload, DDL, identity, merge rules, export
│   ├── ios-plan.md                  # this document
│   ├── android-plan.md              # sibling client brief (AND0–AND9)
│   ├── sync-service.md              # sync API spec
│   ├── server-plan.md                  # server implementation brief (SER1–SER9)
│   ├── publishing.md                # repo hygiene, pre-public audit
│   ├── adr/ · learning/ · screenshots/
│   └── (runbooks live in server/deploy/runbooks/)
├── shared/                          # the cross-platform contract — do not fork per platform
│   ├── openapi.yaml                 # sync API contract (generated at SER1, linted in CI)
│   ├── item.schema.json             # JSON Schema for the payload envelope (schemaVersion 1)
│   ├── schema.sql                   # DDL text, used verbatim by GRDB and (later) Room
│   ├── merge-spec.md                # merge algorithm + worked examples
│   └── fixtures/                    # API payloads + merge vectors for both test suites
├── ios/
│   ├── project.yml                  # XcodeGen spec — source of truth for the Xcode project
│   ├── Mosaic.xcodeproj/            # GENERATED, gitignored
│   ├── scripts/
│   │   ├── generate-secrets.sh      # ../../.env -> Mosaic/Generated/Secrets.swift
│   │   └── bootstrap.sh             # xcodegen + simulator creation + build sanity check
│   ├── Packages/MosaicCore/         # local SPM package: models, networking, store, settings
│   │   ├── Package.swift
│   │   ├── Sources/MosaicCore/
│   │   └── Tests/MosaicCoreTests/
│   ├── Mosaic/                      # app target: SwiftUI only
│   │   ├── App/
│   │   ├── Features/
│   │   ├── DesignSystem/
│   │   ├── Resources/               # Assets.xcassets, Fonts/, PrivacyInfo.xcprivacy
│   │   └── Generated/Secrets.swift  # generated, gitignored
│   ├── MosaicTests/                 # app-level tests (view models, formatting)
│   └── MosaicUITests/               # one smoke test
├── server/                          # TypeScript sync service (Fastify + Zod + pg)
│   ├── src/                         # app, routes, db, auth, quota, crypto, telemetry
│   ├── test/                        # vitest, real Postgres in CI
│   ├── migrations/                  # forward-only SQL (node-pg-migrate)
│   ├── Dockerfile                   # multi-stage, node:22 distroless, non-root, multi-arch
│   ├── compose.yaml                 # local + prod stack (postgres, app, caddy, prometheus)
│   └── deploy/                      # compose overrides, Caddyfile, backup, runbooks
├── android/                         # Jetpack Compose app (its own plan, same contract)
└── .github/workflows/               # ios.yml, android.yml, server.yml, contract.yml (path-filtered)
```

`shared/` exists so the two native apps cannot drift: one DDL, one payload schema, one fixture
set. A schema change is a single diff reviewed once, and each platform's tests read the same
files. `MosaicCore` loads its test fixtures from `../../shared/fixtures` via a
`#filePath`-relative path or an SPM resource copy — decide in IOS1 and document it in
`AGENTS.md`.

Why two targets instead of one: `MosaicCore` must not import SwiftUI/UIKit, so it builds and
tests on macOS with `swift test` (seconds, no simulator). That is what lets subagents verify
their work in parallel, and it is also the layer that maps 1:1 onto Android later.

**XcodeGen, not a hand-edited `.xcodeproj`.** Parallel agents cannot merge a binary
`project.pbxproj`. `ios/project.yml` is the only project source; `.xcodeproj` is regenerated
and gitignored. Install with `brew install xcodegen` (not present on this machine yet).

### 4.2 `ios/project.yml` requirements

- `name: Mosaic`, deployment target `iOS: "26.0"`, `SWIFT_VERSION: "6.0"`,
  `TARGETED_DEVICE_FAMILY: "1"`, `GENERATE_INFOPLIST_FILE: YES`.
- Targets: `Mosaic` (application), `MosaicTests` (unit, host = Mosaic),
  `MosaicUITests` (UI, host = Mosaic).
- Local package dependency `ios/Packages/MosaicCore`; remote `GRDB.swift` (pin the resolved
  version in `Package.resolved`, commit that file).
- Build phase (pre-compile) running `ios/scripts/generate-secrets.sh`.
- `Info.plist` keys: `CFBundleDisplayName = Mosaic`, `UILaunchScreen = {}`,
  `ITSAppUsesNonExemptEncryption = NO`, supported orientations portrait + landscape (not
  upside-down), no ATS exception needed (all origins are HTTPS).
- `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` for the app target.
- Simulator builds: `CODE_SIGNING_ALLOWED=NO`; device builds use the user's team (leave
  `DEVELOPMENT_TEAM` unset in the file, set it in Xcode if a device build is needed).

### 4.3 Toolchain reality on this machine

- Xcode 27.2 (build 27B52), Swift 6.4.2, Ruby 4.0.10, CocoaPods 1.17.0 (unused).
- iOS 27.2 simulator **runtime is installed but no simulator devices exist**. Bootstrap must
  create one:
  ```bash
  xcrun simctl create "Mosaic iPhone" com.apple.CoreSimulator.SimDeviceType.iPhone-17 \
      com.apple.CoreSimulator.SimRuntime.iOS-27-2
  ```
- The minimum target is **iOS 26**, but the only installed runtime is 27.2. The default CI
  destination stays 27.2; if the exact Liquid Glass appearance on the 26.x release matters,
  install a 26.x runtime from Xcode's Components pane and run the UI smoke test there once.
- Not installed: `xcodegen`, `swiftlint`, `swiftformat`, `xcbeautify`. IOS0b installs
  xcodegen (user-approved `brew install`). Lint/format are optional; do not make the build
  depend on them.

### 4.4 Secrets

`ios/scripts/generate-secrets.sh` reads `../../.env`:

```
IGDB_CLIENT_ID=…
IGDB_CLIENT_SECRET=…
OPEN_LIBRARY_USER_AGENT=YourApp/1.0 (you@example.com)
```

and writes `ios/Mosaic/Generated/Secrets.swift`:

```swift
enum Secrets {
    static let igdbClientID = "…"
    static let igdbClientSecret = "…"
    static let openLibraryUserAgent = "…"
}
```

Rules:
- Fail the build with an explicit message when `.env` or a key is missing (the Flutter app
  rethrows at runtime instead — that is a crash, not a build error).
- Also validate that `OPEN_LIBRARY_USER_AGENT` contains `@` (Open Library's documented policy
  wants a contact address).
- Document in README: a client secret inside a shipped binary is extractable; this is accepted
  for a personal app. If the app is ever distributed publicly, move IGDB auth behind a small
  proxy.

### 4.5 Asset sources to copy from `../../mosaic`

| Flutter asset | Destination | Use |
|---|---|---|
| `assets/icons/sort-*.svg` (4) | `Assets.xcassets` (SVG is supported as a vector image set, template rendering) | sort menu rows — keeps exact iconography |
| `assets/placeholders/cover_placeholder.jpg` | `Assets.xcassets` | detail/cover fallback |
| `assets/placeholders/thumb_placeholder.png` | `Assets.xcassets` | search row fallback |
| `assets/app_icon/mosaic_icon.png` | `AppIcon` (1024×1024) | app icon |
| `../../mosaic/docs/screenshots/*.jpg` | `docs/screenshots/` (reference only) | visual reference |
| Inter (OFL) 400/500/600/700 | `Resources/Fonts/` + `UIAppFonts` | replaces runtime `google_fonts` download |

---

## 5. Data layer: GRDB/SQLite + canonical JSON

### 5.1 Why not SwiftData (research summary, 2026)

- **SwiftData + CloudKit sync is Apple-only.** CloudKit has no Android client, so choosing it
  ends the cross-platform plan. Sync rules also force every property optional, forbid unique
  constraints, and allow only additive schema changes once deployed.
- **SwiftData's store is opaque** (Core Data under the hood). Cross-platform sync needs
  tombstones, deterministic change ordering and "apply remote batch without re-triggering
  local observation" — all things you want outside an ORM on the sync path.
- **MongoDB Atlas Device Sync (Realm) is dead**: deprecated Sep 2024, removed 30 Sep 2025. Do
  not start there.
- **The viable cross-platform options are SQLite-based.** PowerSync (Swift + Kotlin SDKs,
  Postgres source, client SDKs Apache-2.0, self-hostable) and Couchbase Lite (JSON documents,
  client-server and P2P) both assume a local SQLite/document store with an explicit schema. The
  project instead owns a small HTTP service (ADR 0006) because it needs no email/password
  credentials, keeps the server blind, and is a portfolio-grade learning artefact — but the
  SQLite schema keeps both alternatives available if the service ever becomes a burden.
- **Cross-platform schema parity is the deciding argument:** the same DDL works in Room on
  Android. That is exactly the user's stated goal.

### 5.2 The model: typed columns for querying, JSON for content

The canonical DDL is `shared/schema.sql`, explained in
[`data-contract.md`](data-contract.md) §4. iOS mirrors it in GRDB with the same column names and
affinities; the first migration is `v1_initial` and the schema version lives in `PRAGMA
user_version`.

Rules:

- **Enum raw values are the Flutter enum names** (`game`, `book`, `notStarted`, `inProgress`,
  `finished`), so export/import between platforms needs no mapping table.
- **No duplicate items.** `(category, api_id)` is unique among live rows. Adding an apiId that
  exists only as a tombstone **resurrects that row** (clear `deleted_at`, update
  `payload`/`status`/`modified_at`) instead of inserting a second row.
- **Delete is a soft delete** (`deleted_at = now`). Every read filters `deleted_at IS NULL`.
  Tombstones are never purged locally; only the sync service garbage-collects account data.
- **Every write sets `updated_at = now()`**; it is the sync metadata, distinct from the
  user-facing `modified_at`.
- `payload` is the sync unit (see §5.5); the UI never reads it directly, only the decoded `Item`
  and its precomputed display snapshot.

### 5.3 Canonical payload document

The envelope, its rules and both examples live in [`data-contract.md`](data-contract.md) §1 —
that document wins. iOS-specific notes:

- Decode the payload once when reading a row into an `Item`; never walk the JSON in a view.
- Store it verbatim (`payload TEXT`) so a parser fix never needs a schema migration.
- `display` is recomputed on: detail arrival, import, and any merge that changes the payload.
  It is derived data, never edited by hand.
- `display.name`, `display.shortDesc` and cover resolution follow `data-contract.md` §1.

### 5.4 Identity: deterministic ids (mandatory)

`id = UUIDv5(MOSAIC_NAMESPACE, "<category>:<apiId>")` — the namespace, algorithm and the four
test vectors are frozen in [`data-contract.md`](data-contract.md) §3. Two devices that add the same
book offline converge on the same primary key, so "added twice" is an upsert rather than a merge
problem.

- A test asserts `shared/fixtures/identity.json` on a clean install and after reinstall.
- A second test asserts every persisted item has a non-empty `apiId` (the UI only adds from
  search results; a random UUIDv4 is a bug, not a fallback).
- Re-adding a deleted item reuses the same row (tombstone resurrection), never a second row.

### 5.5 Sync client (app side)

The app ships **working without sync** and gains it behind one protocol:

```
ItemRepository (local SQLite, only writer)
  └── SyncProvider
        ├── NoopSync        // default: what v1 runs
        └── MosaicSync      // docs/sync-service.md
```

- **Account creation is explicit**, from a dedicated screen with the consent copy in
  `docs/sync-service.md` §4.1 (encrypted on device, anonymous, 12-month retention with warning,
  no recovery, delete anytime). No account is created implicitly by adding an item.
- **Pairing** uses the blind-mailbox flow (§3.3): the pairing secret `S` exists only inside the
  QR (`mosaic://pair?v=1&id=<sha256(S)>&s=<server>`); the server relays a sealed box it cannot
  open. Fallbacks ship in v1: copy/paste the pairing text, reveal the sync key behind a
  confirmation, and export/import.
- Key storage: Keychain, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. Never in
  UserDefaults, never in logs, never in an export.
- Triggers: on launch after bootstrap, on `scenePhase == .active`, and debounced ~2 s after a
  mutation. `BGAppRefreshTask` later; never required for correctness.
- Payloads are encrypted before upload (AES-GCM + HKDF, §3.1 of the service spec); the server
  stores opaque blobs.
- Conflicts are silent (server-rev LWW). Failures are surfaced once, calmly:
  "Couldn't sync. Your changes are saved on this device."
- **Debug builds** default the sync server URL to `http://127.0.0.1:8080`, reached through an
  SSH tunnel to the dev host. That needs an ATS exception scoped to localhost
  (`NSAllowsLocalNetworking`); release builds carry no exception and accept HTTPS only.
- Settings → Sync, when connected: copyable **account ID**, last sync, "Sync now",
  "Add a device" (QR), "Disconnect from sync" (removes the key, keeps items), "Rotate sync key"
  (the only real revocation — other devices must re-pair), "Delete account and server data".
  There is no device list.
- When disconnected or never connected: a single "Sync is optional" row that opens the creation
  screen. The 11-month retention warning appears here and as a collection banner.

---

## 6. Module map and ownership

`MosaicCore` (no SwiftUI/UIKit imports; builds on macOS):

| Path | Responsibility |
|---|---|
| `Models/Item.swift` | `Item`, `ItemCategory`, `ItemStatus`, `ItemOrder`, `DetailState` |
| `Models/Item+Display.swift` | `name`, `shortDesc`, `thumbURL`, `coverURL`, `summary`, `storyInfo`, `itemInfo` |
| `Models/Payload.swift` | `ItemPayload` envelope, `DisplaySnapshot`, encode/decode |
| `Models/IGDB/*.swift` | `IgdbGame`, `IgdbCover`, `IgdbGameInfo`, `GameType` (Codable, snake_case keys) |
| `Models/OpenLibrary/*.swift` | search doc, editions, work, edition types |
| `Store/AppDatabase.swift` | GRDB `DatabasePool`, `DatabaseMigrator`, queries |
| `Store/ItemRepository.swift` | protocol + GRDB implementation (the only writer) |
| `Store/Observation.swift` | `ValueObservation` → `AsyncStream<[Item]>` per bucket |
| `Settings/SettingsStore.swift` | theme, sort order, filters, recent searches (UserDefaults) |
| `Networking/HTTPClient.swift` | URLSession wrapper, 10 s timeout, typed `APIError`, logging |
| `Networking/RateLimiter.swift` | actor that **waits** (never drops) |
| `Networking/IGDBClient.swift` | OAuth token actor + games search |
| `Networking/OpenLibraryClient.swift` | search + work + edition details |
| `Networking/SearchService.swift` | concurrent fan-out, interleave, dedupe, pagination, partial errors |
| `Networking/ImageLoader.swift` | `URLCache` + downsampling, async bytes |
| `Secrets/SecretsTemplate.swift` | placeholder that fails loudly if generation was skipped |

`Mosaic` app target:

| Path | Responsibility |
|---|---|
| `ios/Mosaic/App/MosaicApp.swift` | `@main`, builds `AppEnvironment`, injects it |
| `ios/Mosaic/App/AppEnvironment.swift` | database, repository, clients, settings — one composition root |
| `ios/Mosaic/App/RootView.swift` | `TabView` (3 status tabs + Settings), tab-scoped `NavigationStack` |
| `Features/Collection/*` | grid tab, `CollectionViewModel`, toolbar, empty state |
| `Features/Search/*` | search screen, `SearchViewModel`, rows |
| `Features/Detail/*` | detail screen, `DetailViewModel`, share transferable |
| `Features/Settings/*` | theme picker, About/attribution, export/import |
| `DesignSystem/*` | `Theme`, `Color+Palette`, `Typography`, `MasonryLayout`, `CoverImage`, `CategoryRibbon`, `Toast` |
| `Resources/*` | assets, fonts, privacy manifest |

---

## 7. Domain rules (port these exactly)

### 7.1 Category / status / order

- `ItemCategory`: `game`, `book` (icon: `gamecontroller.fill` / `book.closed.fill`).
- `ItemStatus`: `notStarted`, `inProgress`, `finished` (display: "Not Started", "In Progress",
  "Finished").
- `ItemOrder`: `addedAsc`, `addedDesc`, `modifiedAsc`, `modifiedDesc`. Global, persisted, and
  cycled in the Flutter app — on iOS use a `Menu` with the four options and a checkmark.
- Filters are **per range** in the source app: `list` and `search` each store one Bool per
  category, shared across all three status tabs. The Flutter README's "separate filter
  settings per tab" is inaccurate; keep the actual behaviour (and fix the iOS README wording).

### 7.2 Display derivation

The canonical rules — cover URL precedence, `shortDesc`, and the ordered `storyInfo` /
`itemInfo` lists — live in [`data-contract.md`](data-contract.md) §1.1. iOS notes:

- Compute once when the payload is written (detail arrival, import, merge); never in a view.
- Store the result in `display`; the grid and the detail screen read the same values.
- Test the order explicitly: excerpt de-duplication (`Excerpt`, `Excerpt 2`) and the metadata
  rows are user-visible.

### 7.3 Search behaviour

- Debounce 400 ms (Flutter: 750 ms — too slow with `.searchable`).
- Query trim; empty query clears results and errors, shows recents.
- Escape for APICalypse: backslash → `\\`, quote → `\"`, strip `\n`/`\r`; if the sanitised
  term is empty, return no results instead of sending `search "";`.
- Run IGDB and Open Library **concurrently**; interleave `game, book, game, book…`; keep
  partial results when one source fails; expose per-source state
  (`idle | loading | ok(count) | failed`).
- Cancel in-flight work when the query changes (`.task(id:)` + generation check).
- Added-state check is **one batch query** (`SELECT api_id, category FROM item WHERE
  deleted_at IS NULL` intersected in memory), never one query per row.
- Pagination: 50 per page per source, `Load more` on scroll to the last row; dedupe by
  `(category, apiId)`.
- Recent searches: last 8, persisted, shown as a list with clear-all.

---

## 8. Flutter defects that must be fixed in the iOS port

Each row is a requirement with an acceptance test. "Parity" is *not* an excuse to reproduce a
bug.

| # | Flutter defect (reference) | iOS requirement |
|---|---|---|
| 1 | `IgdbService.search` drops a request made <250 ms after the previous one and returns `[]` (`lib/services/igdb_service.dart:44-54`) | `RateLimiter` actor **awaits** until the interval elapses; a search immediately after another must still return results (unit-tested with an injected clock) |
| 2 | IGDB query is built by interpolation of the raw term → a `"` breaks the request (`igdb_service.dart:69`) | escape `\` and `"`, strip CR/LF; test with `Gravity Rush ""` and `a\b` |
| 3 | No cancellation / version guard → slow older search overwrites a newer one | generation counter + `Task` cancellation; test with two stubbed responses returning out of order |
| 4 | No pagination (IGDB `limit 100`, OL default) | 50/page both sources + `Load more`, dedupe |
| 5 | N+1 `isApiIdAdded()` per result (`mosaic_data.dart:95-97`) | one bulk added-set query per page |
| 6 | IGDB and OL queried sequentially (`mosaic_data.dart:61-79`) | concurrent fan-out, interleaved results |
| 7 | `ListView` built with an eager `for` (`search.dart:76-88`) | `List`/`LazyVStack` with lazy rows |
| 8 | `notifyListeners()` on every step rebuilds whole trees; `Consumer` wraps the `Scaffold` (`waterfall_items.dart:43`) | GRDB observation scoped to the visible bucket; no global object that rebuilds all tabs |
| 9 | `getItemsWithStatus()` re-filters and re-sorts on every rebuild (`mosaic_data.dart:125-155`) | SQL `WHERE status = ? AND deleted_at IS NULL ORDER BY …` with indexes |
| 10 | Computed getters re-traverse nested payloads on every access (`item.dart:98-234`) | `display` snapshot computed once at write time (§5.3) |
| 11 | Missing error handling in `addOrUpdateItem`/`deleteItemApiId` callers, `init`, `readItems`, share | every async path returns `Result`/throws, UI shows an error and never crashes; store failures are logged via `os.Logger` |
| 12 | Detail retry impossible: `needsDetailRequest` is cleared even on failure (`mosaic_data.dart:195-198`) | `detail_state`: `pending` → `complete`, or `failed` with a **Retry** button and the flag kept until success |
| 13 | Side effect during `build()` (`item_detail.dart:31-37`) | load in `.task`/`.onAppear`, never in `body` |
| 14 | Force unwraps that can crash (`gameType!.type!`, `info.name!`, `firstSentence.value!`, `contributor.role!`, `openLibraryBook.key!`, `coverBig!` in share) | all optionals handled; a malformed payload must render "No title"/omit the row |
| 15 | `storyInfo`/`itemInfo` rely on ordered `Map` | ordered arrays (`data-contract` §1.1) |
| 16 | Book covers fall back to a work OLID and use `?default=false` | `data-contract` §1.1 |
| 17 | Share force-unwraps `coverBig` and downloads with no timeout; text interpolates `null` for a missing summary (`item_detail.dart:44-58`) | share text built safely (omit empty parts); image download with 10 s timeout; on failure share text only |
| 18 | `Database.write` writes the record twice on insert (`database.dart:60-69`) | single `INSERT ... ON CONFLICT` |
| 19 | `isAdded` is mutable runtime state on the persisted model | derived from the store (`apiId` set), never persisted |
| 20 | No duplicate protection; same apiId can be added twice | unique index + resurrection (§5.2) |
| 21 | Open Library throttled at 250 ms (4 req/s) — above the 3 req/s identified limit (TODO.md) | 400 ms minimum interval (~2.5 req/s), `User-Agent` always sent |
| 22 | Token validity from a local timestamp; a 401 is not retried (`igdb_auth_result.dart:38`) | expiry = `issued + expires_in - 300`; cache in Keychain; on 401 clear and re-auth once, then fail cleanly |
| 23 | Search UX gaps: no per-source progress, no retry, no empty state, no recents | per-source progress, retry button, `ContentUnavailableView`s, recents |
| 24 | Fixed font sizes; images have no accessibility labels; material icons have no VoiceOver value | Dynamic Type via `relativeTo`, `accessibilityLabel` on covers/ribbons, labels on all toolbar buttons |
| 25 | FAB overlaps the last grid row | bottom content inset of 88 pt in the grid |
| 26 | `google_fonts` downloads Inter at runtime | Inter bundled; no network needed to render text |
| 27 | `hurl/` is a separate manual API smoke suite | opt-in exit-test XCUITest gated by `MOSAIC_LIVE_API=1` (keeps API contracts checked without CI secrets) |

---

## 9. UI specification — iOS 26, Liquid Glass

### 9.0 Principles

1. **Chrome is glass, content is solid.** Translucency belongs to bars, toolbars, sheets and
   controls. Covers, text, tables and cards stay on opaque surfaces so contrast survives
   sunlight, screenshots and accessibility settings.
2. **Native controls first.** No Material look-alikes: no FAB, no coloured app-bar backgrounds,
   no snackbars, no custom segmented controls.
3. **One information architecture, two expressions.** iOS and Android share screens and flows;
   each looks unmistakably of its platform. Nothing is "ported pixel-for-pixel".
4. **Accessibility is a gate, not polish.** Reduce Transparency, Increase Contrast, Dynamic Type
   XXXL and VoiceOver are verified per screen in IOS5/IOS7, not at the end.

### 9.1 Liquid Glass rules

Use the system glass APIs (iOS 26) rather than re-implementing blur:

| Surface | Treatment |
|---|---|
| Tab bar | native `TabView` glass bar; `.tabBarMinimizeBehavior(.onScrollDown)` so the grid gains height while scrolling |
| Navigation bar / toolbar | native glass; `ToolbarSpacer` grouping; glass button style for icon actions |
| Sort + filter cluster | `GlassEffectContainer` with two glass buttons (keeps adjacent glass from double-blurring) |
| Sheets (filters, pairing, account) | native sheet with glass chrome, `.presentationDetents` |
| Segmented status picker | system control with glass appearance — no custom styling |
| Alerts / confirmations | system dialogs only |
| Cover cards, overlays, metadata table, story cards | **solid** surfaces, no glass |
| Transient errors | inline banner on a standard material, never a glass toast |

- Content scrolls **under** the bars; use the system scroll-edge effect so covers fade correctly
  beneath the tab bar and toolbar.
- Tint comes from the system plus the single accent `#3B82F6`. Do not set custom blur colours or
  opacities.
- **Reduce Transparency** must fall back to opaque system backgrounds (system handles most of it;
  verify any custom `glassEffect`); **Increase Contrast** must keep body text at ≥ 4.5:1 and the
  grid name overlay at ≥ 3:1 against the scrim.
- Dark/light follows the system; the theme preference forces `.preferredColorScheme`.
- Haptics: `.selection` on tab/status change, `.success` on add, `.warning` on delete.

### 9.2 Content palette and type

- Content colours keep the Flutter palette as asset-catalog light/dark pairs: `veryDarkGrey`,
  `darkGrey`, `mediumGrey`, `lightGrey`, `veryLightGrey`, `darkWhite`, `scaffold`
  (`#FFFFFF`/`#121212`), accent `#3B82F6`. Chrome colours from Flutter (`darkWhite` app bars,
  coloured nav bars) are **dropped** — that is the system's job now.
- Type: Inter bundled (OFL); `.font(.custom("Inter", size:relativeTo:))`. Scale: h1 32/700,
  h2 24/600, h3 18/500, body 16/400, secondary 14/400, tertiary 12/400.
- Covers: radius 12; category ribbon = accent background, 4 pt padding, bottom-left radius 8,
  white SF Symbol.

### 9.3 Root

`TabView` with `Not Started` (`tray.full`), `In Progress` (`eye`), `Finished` (`archivebox`),
`Settings` (`gearshape`). Each status tab owns its own `NavigationStack`. Labels always visible
(no toggle, no custom bar). The glass tab bar floats over content.

### 9.4 Collection tab

- Large navigation title naming the status; glass toolbar with the sort `Menu` leading (four
  options, current one checked, ported SVG icons) and filter + `+` trailing.
- Filter opens a `.sheet` with `.presentationDetents([.medium])` and two selectable category
  cards; the toolbar button tints accent while a filter is active.
- Body: `MasonryLayout`, `columns = max(2, Int(ceil(width / 300)))` (Flutter's 300 pt rule → two
  columns on iPhone, three in landscape).
- Card: **solid**, opaque cover with real aspect ratio (2:3 placeholder while loading), ribbon
  top-right, 12 pt name overlay on a `#21252999` scrim (not glass), rounded 12, accent 3 pt
  border when selected.
- Empty bucket: `ContentUnavailableView("Nothing here yet", systemImage: "square.stack.3d.up")`
  with an Add button. Filtered-to-zero: different copy plus "Clear filters".
- Bottom content inset clears the floating tab bar (measure, don't hardcode 88 pt).
- The 11-month "server copy will be deleted" banner (if sync is connected) sits above the grid.

### 9.5 Search

- Pushed screen; `.searchable` with a glass field in the nav bar, `.searchScopes`
  (All / Games / Books), `.searchSuggestions` = recent searches.
- Rows are solid `List` rows: 60×60 thumb, title (2 lines), category symbol + `shortDesc`,
  trailing add (`plus.circle.fill`) or delete (`trash.circle.fill`) button.
- States: recents/hint, loading, results, per-source error banner with Retry, empty
  (`ContentUnavailableView.search`). `Load more` row at the end of each source's page.
- Adding uses the tab's target status, `.success` haptic; removing asks for confirmation.

### 9.6 Detail

- `NavigationStack` push, inline title, glass share button (`ShareLink`).
- States: `pending` → `ProgressView("Loading details…")`; `failed` → message + Retry (status,
  share and delete remain usable); `complete` → content.
- Content: cover (max 260 pt, solid card, ribbon), `shortDesc`, glass segmented status picker,
  `Refresh date` + info popover, summary, story sections, metadata table, destructive delete.
- Metadata table: two columns (1:2), hairline separators, 8 pt padding, insertion order from
  (`data-contract` §1.1) preserved.
- Delete: `.confirmationDialog` with a destructive role; pop on success.
- Share: `Transferable` writes `Mosaic-<name>.jpg` (cover downsampled to 1200 px) plus a `.txt`
  (name, `shortDesc`, summary, URL). Image timeout 10 s → text-only. Never `nil`, never a crash.

### 9.7 Settings and the sync screens

Sections, in this order:

1. **Appearance** — segmented White / Black / System.
2. **Sync** — the only entry point to sync:
   - *Not connected:* one explanatory row ("Sync is optional. Your collection works offline.")
     and two buttons: **Create anonymous account**, **I have a sync key**.
   - *Connected:* copyable account ID, last sync time, "Sync now", "Add a device",
     "Disconnect from sync" (removes the key, keeps items), "Rotate sync key" (the only real
     revocation), "Delete account and server data".
   - The 12-month retention sentence lives here permanently, and the 30-day warning appears when
     the account is 11 months idle.
3. **About** — version, "Powered by IGDB" (required by IGDB's terms), Open Library attribution,
   AGPL-3.0, privacy policy link.
4. **Data** — Export collection (JSON, data only, never the key), Import via `.fileImporter`.
5. **Danger zone** — Delete all items on this device (separate from deleting the account).

Dedicated screens (not a toggle):

- **Create account** — the consent copy from `docs/sync-service.md` §4.1 verbatim (encrypted,
  anonymous, retention with warning, no recovery, delete anytime) with `Create` / `Not now` and
  the policy link. Creating shows the account ID with a copy button and "Add another device".
- **Add a device (primary)** — QR, 120 s countdown, "make sure nobody can see this screen",
  "Copy pairing code", "Reveal sync key" behind a confirmation that names the clipboard risk.
- **Join (secondary)** — Scan QR (in-app scanner), Paste pairing code, Enter sync key.

### 9.8 Deliberate deviations from the Flutter UI

1. `+` in the navigation bar instead of a FAB.
2. Sort is a `Menu` with a checkmark instead of a cycling button + snackbar.
3. `.searchScopes` (All / Games / Books) instead of a two-toggle filter sheet in search.
4. No duplicated big title under the detail cover (the navigation title carries it).
5. "Only update" is relabelled **"Refresh date"** with a footer explanation.
6. The navigation-label toggle is removed (iOS tab bars always label).
7. Real empty states instead of an empty grid.
8. Liquid Glass chrome instead of the Flutter palette's coloured bars.
9. Sync is an account flow with consent, not a settings toggle.

### 9.9 Icon and launch

- App icon from the existing `mosaic_icon.png` art, exported through **Icon Composer** as a
  layered iOS 26 icon (light, dark, tinted variants) — a modern signal, and free polish.
- Launch screen: `scaffold` background with the glyph, no spinner (bootstrap is fast and the
  splash state already renders progress if needed).

---

## 10. Test plan

Fast lane (`swift test --package-path ios/Packages/MosaicCore`, no simulator):

1. **Decoding fixtures** — copy `../../mosaic/test/fixtures/*.json` and
   `../../mosaic/lib/services/examples/*.json` into `shared/fixtures/`. Assert IGDB game, OL search/work/edition parse,
   including `description` as String *and* as `{value}`, `first_sentence` as an object,
   `contributions` as `[String]` and as `[{name}]`.
2. **Display derivation** — `name`, `shortDesc` (game with/without type+date; book with
   edition / without editions), `thumbURL`/`coverURL` (IGDB `thumb`→`thumb_2x`, OL `cover_i`,
   OL edition OLID, work-only → nil), `summary`.
3. **storyInfo** — port the 5 existing `item_test.dart` cases plus ordering assertions.
4. **itemInfo** — order, `\n` joining, missing fields omitted, contributor roles.
5. **Payload round-trip** — encode → decode → equal; unknown fields preserved; version bump
   rejects future versions gracefully.
6. **Store** — insert/update/soft-delete/resurrect, unique constraint on `(category, apiId)`,
   `allItems` excludes tombstones, sort permutations, category filter, bulk added-set.
7. **Migrations** — v1 creates the schema on a temp file; reopening is idempotent.
8. **Query escaping** — `"`, `\`, newline stripped, empty result.
9. **Rate limiter** — injected clock: second call waits (never drops); N calls respect the
   interval.
10. **Auth** — expiry boundary (`expires_in - 300`), single-flight auth, 401 → one re-auth.
11. **Search service** — concurrent fan-out, interleave order, dedupe, partial failure, paging,
    cancellation (two stubs completing out of order → newer result wins).
12. **Settings** — round-trip for theme/order/filters/recents; defaults.

Networking tests use a custom `URLProtocol` stub (no third-party dependency). Assert method,
path, query items, `User-Agent`, `Client-ID`/`Authorization` headers and APICalypse body.

Sync layer (IOS10, against the local server in compose):

13a. Account creation is idempotent, deletion cascades, rotation invalidates the old key.
13b. Pairing: happy path, wrong secret (decrypt fails cleanly), expired, double claim, pasted
     code, revealed key.
13c. 401 handling: deleted account and rotated key both drop the key and inform the user without
     crashing; queued local changes remain.

UI layer (`xcodebuild test`, simulator):

13. `MosaicTests`: view-model state machines (empty → loading → results/error, retry, paging
    append, added-set toggling) with a fake repository.
14. `MosaicUITests`: one smoke test — launch, switch all 4 tabs, open Settings, toggle theme,
    relaunch with `-uiTestSeed` and confirm one seeded card opens the detail screen.
15. Opt-in exit test `LiveAPITests` (`MOSAIC_LIVE_API=1`): auth + one IGDB search + one OL
    search + work + edition, asserting non-empty results. Replaces `hurl/`; never runs by
    default.

Manual QA matrix before calling it done: light/dark/system, offline at launch, offline during
search, offline during detail load, delete-from-detail, add-from-search, filter both on/off,
sort all 4 orders, Dynamic Type at XXXL, VoiceOver pass over grid + detail, share with and
without a cover, import a hand-edited JSON file, empty collection.

---

## 11. Phases for subagents

Rules for every phase:

- One agent per phase. Inside a phase, split by file: **never two agents in the same file.**
- The orchestrator alone owns `ios/project.yml`, `ios/Packages/MosaicCore/Package.swift`, the
  root `.gitignore`/`AGENTS.md`/`README.md`, everything under `shared/`, and
  `ios/Mosaic/App/{MosaicApp,AppEnvironment,RootView}.swift`.
- Never edit generated files (`ios/Mosaic.xcodeproj`, `ios/Mosaic/Generated/Secrets.swift`,
  `Package.resolved`).
- No `git add`/`commit`/`push` unless the user asks in that request.
- Every phase must leave `swift build` (core) and `xcodebuild build` green, and must add tests
  for anything logic-bearing.

### 11.0 Learning note per phase

This project is also the learning vehicle, so every phase ends with a one-paragraph note in
`docs/learning/` (concepts covered + one exercise). Deliberate exercises:

| Phase | Concepts | Exercise |
|---|---|---|
| IOS0b | XcodeGen, SPM, asset catalogs, PrivacyInfo | build a throwaway `MasonryLayout` spike; measure `sizeThatFits` |
| IOS1 | Codable, optional types, JSON quirks | make a fixture with `description` as string *and* object and make both decode |
| IOS2 | SQL, migrations, indexes, observation | drop the unique index, insert a duplicate, restore it |
| IOS3 | Swift concurrency, actors, cancellation, rate limiting | reproduce the Flutter dropped-request bug, then prove the actor fixes it |
| IOS4 | composition root, dependency injection, app lifecycle | swap NoopSync for a fake that fails, confirm offline still works |
| IOS5 | custom layout, Dynamic Type, VoiceOver | run XXXL + VoiceOver on the grid and fix every clip |
| IOS6 | debounce, task cancellation, pagination | two out-of-order stubs; assert the newer query wins |
| IOS7 | Transferable, file sharing, state machines | share without a cover and with a 404 image |
| IOS8 | Keychain, crypto, UX for destructive actions | rotate the key and prove old ciphertext is unreadable |
| IOS10 | sync protocol, CAS retries, conflict reasoning | force a 409 with two simulators and trace the merge |
| IOS11 | observability, SLOs, backup/restore | restore a dump into a clean container and diff item counts |

### IOS0a — Contract artifacts (blocking for both clients, orchestrator)

Deliver: `shared/schema.sql` (canonical DDL), `shared/item.schema.json` (payload envelope,
`schemaVersion: 1`), `shared/fixtures/identity.json` (the four vectors in `data-contract.md` §3),
`shared/fixtures/api/` (copied and anonymised from `../mosaic/test/fixtures` and
`../mosaic/lib/services/examples`), `shared/fixtures/merge/` (one case per rule in
`data-contract.md` §5), and `data-contract.md` §1.1 as the single home of display derivation.
No Swift, no Kotlin, no server code.

Gate: fixtures are valid JSON; the four identity vectors reproduce; `shared/schema.sql` creates the
table on a scratch SQLite file; a stub test in each client reads the same fixture files.

### IOS0b — iOS scaffold, tooling, design system (blocking, serial)

Deliver: `.env.example`; `ios/scripts/generate-secrets.sh`; `ios/scripts/bootstrap.sh`;
`ios/project.yml`; `ios/Packages/MosaicCore/Package.swift` (GRDB dependency); skeleton types
compiling; asset catalog (palette, placeholders, sort SVGs, app icon, Inter);
`Theme`/`Typography`/`CoverImage`/`MasonryLayout`/`CategoryRibbon`; simulator creation.

Gate: `cd ios && xcodegen generate` → `swift build --package-path ios/Packages/MosaicCore` →
`xcodebuild -project ios/Mosaic.xcodeproj -scheme Mosaic -destination 'platform=iOS
Simulator,name=Mosaic iPhone' build` all succeed. `MasonryLayout` has a snapshot-free unit test
(heights/columns via `sizeThatFits`).

`shared/openapi.yaml` is **not** an IOS0b artifact: it is generated from the server's Zod schemas in
SER1. Do not hand-write it.

### IOS1 — Models and payload (blocking for IOS2/IOS3; parallel with AND1 after IOS0a)

Deliver: `Models/*` + `Models/IGDB/*` + `Models/OpenLibrary/*`, `Payload.swift`,
`Item+Display.swift`, `Secrets/SecretsTemplate.swift`, fixture copies.

Gate: tests 1–5 green. Malformed-payload tests pass without crashes.

### IOS2 — Store (can start with IOS1's protocols)

Deliver: `Store/AppDatabase.swift`, `ItemRepository.swift` + GRDB implementation,
`Observation.swift`, `Settings/SettingsStore.swift`.

Gate: tests 6–8, 12 green; `swift test` completes in < 10 s.

### IOS3 — Networking (can start with IOS1's protocols)

Deliver: `HTTPClient`, `RateLimiter`, `IGDBClient` + token actor, `OpenLibraryClient`,
`SearchService`, `ImageLoader`.

Gate: tests 9–11 green. No request is ever dropped; every request has a 10 s timeout; errors are
typed, never `fatalError`.

### IOS4 — App shell (needs IOS0b; wiring after IOS2/IOS3)

Deliver: `MosaicApp`, `AppEnvironment`, `RootView`, bootstrap/splash state
(`loading → ready | failed(message)`), theme injection, `Strings.swift`.

Gate: app launches to the empty-state grid with 4 working tabs; `xcodebuild test` smoke passes;
launch with a deliberately missing DB path shows an error screen, not a crash.

### IOS5 — Collection feature

Deliver: `Features/Collection/*`, sort menu, filter sheet, empty states, `+` routing.

Gate: seeded UI test finds cards in the right order, switching sort/status/filters updates the
grid; VoiceOver labels present; Dynamic Type XXXL does not clip the overlay name.

### IOS6 — Search feature

Deliver: `Features/Search/*`.

Gate: view-model tests for debounce/cancel/paging/partial-failure/retry; UI test adds and
removes a seeded result; scope changes re-query only the selected source.

### IOS7 — Detail feature

Deliver: `Features/Detail/*`, `ItemShare` `Transferable`, delete confirmation, retry state.

Gate: tests for pending/failed/retry/complete; share produces a non-empty text and (when the
image stub succeeds) a file; delete pops and removes the row.

### IOS8 — Settings, About, export/import, accessibility polish

Deliver: `Features/Settings/*`, export/import, attribution, privacy manifest, optional zoom
transition, haptics, accessibility audit.

Gate: export produces a file that imports into a fresh database with the same item count;
attribution links open; privacy manifest valid (`plutil`/Xcode report clean).

### IOS9 — QA and release readiness

Deliver: full manual matrix, Instruments pass (launch, scroll, search), offline behaviour,
error copy review, App Store metadata draft (description, keywords, privacy answers), final
`README`/`AGENTS.md` update.

Gate: no compiler warnings, all tests green, manual matrix signed off, `flutter`-free offline
launch verified in Airplane Mode.

### IOS10 — Sync client (after IOS2/IOS3; parallel with IOS8)

Deliver: `SyncProvider` + `MosaicSync` in `MosaicCore`, Keychain key storage, payload
encryption, QR/text pairing, sync settings section, conflict-safe retry on 409/5xx, tests
against a local `server/` instance (docker compose).

Gate: two simulators paired with the same key converge after offline edits in both directions;
a 409 is retried and converges; a wrong key stores garbage that fails to decrypt and is reported
as "no data for this key", not a crash; expiry/backoff covered by tests.

### IOS11 — Portfolio packaging

Deliver: root `README.md` (badges, GIF, 3-line pitch, quickstart), `docs/architecture.md` +
`docs/adr/`, `SECURITY.md`, `CHANGELOG.md`, `Makefile`, status page + uptime badge, privacy/ToS
pages, demo mode (seeded collection, no network), `v1.0.0` tag with screenshots, and a short
case study.

Gate: a reviewer can clone, run `make bootstrap && make test`, take a screenshot, and read the
architecture without asking a question; the repo is legible in five minutes.

### Dependency graph

```
IOS0a ──► IOS0b ──► IOS1 ──► {IOS2, IOS3} ──► IOS4 ──► {IOS5, IOS6, IOS7} ──► IOS8 ──► IOS9 ──► IOS11
                                                     └──► IOS10 (also needs SER1–SER3)
```

IOS2 and IOS3 are parallel after IOS1; IOS5, IOS6, IOS7 are parallel after IOS4. IOS10 needs IOS2/IOS3 and the
server milestone SER1–SER3. IOS11 is last. **IOS0a also unblocks AND0/AND1**, so the mobile tracks can
run on two machines once the contract exists.

### 11.1 Release milestones (demo slice first)

Because this doubles as a job-search artefact, the plan is cut into four shippable milestones
rather than one long march:

| Milestone | Content | Why now |
|---|---|---|
| **M1 — TestFlight** | IOS0a–IOS7 + a minimal Settings screen (appearance only). Complete offline collection app. | something real to show and to put on a CV, months before the service exists |
| **M2 — live sync** | service SER1–SER7, then IOS10 (client). Two paired simulators converge. | the headline technical story |
| **M3 — App Store** | IOS8 (full Settings, sync UI, export/import, accessibility), IOS9 QA, store metadata | public release, AGPL publication |
| **M4 — portfolio** | IOS11 packaging, SER8–SER9 observability/DR, Android next | the polished narrative + second platform |

Nothing in M1 depends on the server, and nothing in M2 changes M1's screens except adding the
Settings → Sync section.

Order of work overall: **iOS app → sync service → Android → hardening + packaging**.

---

## 12. Risks

| Risk | Mitigation |
|---|---|
| Swift 6 strict concurrency slows the port | core is value types + one store actor; views stay `@MainActor`; if blocked, isolate language mode 5 to the app target only and record it in `AGENTS.md` |
| Masonry jank with big collections | measure with 500+ seeded items; fallback to a `UICollectionViewCompositionalLayout` wrapper behind `CollectionGridView` |
| IGDB/OL schema drift | fixtures from the real API + opt-in live exit test; optional fields everywhere |
| Subagents corrupting the Xcode project | XcodeGen + gitignored `.xcodeproj`; only the orchestrator touches `ios/project.yml` |
| Secret leakage | `.env` and `Generated/` gitignored; README warning; proxy if public distribution |
| App Store rejection | privacy manifest, no tracking, IGDB attribution, working offline, no placeholder content |
| Divergence from Flutter on metadata order/labels | ordered arrays + the §1.1 rules and their tests |

---

## 13. Definition of done

- [ ] `cd ios && xcodegen generate` and a clean build from a fresh clone (after `cp .env.example .env`).
- [ ] `swift test --package-path ios/Packages/MosaicCore` green, < 15 s.
- [ ] `xcodebuild test -project ios/Mosaic.xcodeproj -scheme Mosaic` (unit + UI smoke) green on the iOS 27.2 simulator.
- [ ] All 27 rows of §8 covered by a test or a manual QA step.
- [ ] iOS 26 Liquid Glass chrome; content surfaces solid; Reduce Transparency and Increase
      Contrast verified on every screen.
- [ ] Light/dark/system, VoiceOver, Dynamic Type XXXL verified by hand.
- [ ] Offline launch and offline search degrade gracefully with clear copy.
- [ ] Debug builds reach the dev API through the tunnel; release builds refuse cleartext.
- [ ] Export → import round-trip verified; the exported file documents `schemaVersion: 1`.
- [ ] `README.md`, `AGENTS.md`, `LICENSE` (AGPL-3.0) present; `.env` never committed.
- [ ] `shared/schema.sql`, `shared/item.schema.json` and `shared/fixtures/` are the single source
      used by both the iOS tests and the future Android tests; `docs/data-contract.md` explains them.
- [ ] `docs/android-plan.md` is in the repo and linked from `AGENTS.md`.
- [ ] Deterministic ids verified: the same `(category, apiId)` produces the same `UUIDv5` on a
      clean install and after reinstall.
- [ ] Sync is opt-in and its absence changes nothing: full offline use, no error banners.
- [ ] Account creation shows the retention/no-recovery consent text before creating anything.
- [ ] Pairing works via QR, pasted code and revealed key; the sealed key cannot be opened without
      the QR secret; expiry after 120 s and a second claim are refused.
- [ ] Rotating the key invalidates other devices (they prompt to re-pair) and keeps all items.
- [ ] "Disconnect from sync" keeps items; "Delete account" removes server data only.
- [ ] The 11-month retention warning appears in Settings and as a collection banner.
- [ ] `docs/architecture.md`, `docs/data-contract.md`, `docs/sync-service.md` agree with the code
      (checked in IOS11, not assumed).
