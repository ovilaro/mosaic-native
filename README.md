# Mosaic

A local-first catalog for your games and books. Native **iOS** and **Android** clients, an
optional **end-to-end encrypted** sync service, and no account required.

Search IGDB and Open Library, add a game or book to *Not Started*, *In Progress* or *Finished*,
browse a masonry shelf of cover art, and keep everything on your device. Sync is opt-in: your
collection is encrypted on the device before it is uploaded, and the server cannot read it.

**Status:** the shared contract (**IOS0a**), the iOS scaffold (**IOS0b**), the iOS models and
payload (**IOS1**), the local store (**IOS2**), the network layer (**IOS3**), the app shell
(**IOS4**), the collection shelf (**IOS5**), search (**IOS6**), detail (**IOS7**) and
Settings/About/export-import (**IOS8a**) are done. The app builds, the package's 109 tests pass,
and the device suite runs **60 unit tests and 10 UI tests** green. **IOS8 is split**: IOS8a
(Settings, About, export/import) closes M1; IOS8b (danger zone, sync settings polish,
accessibility) comes after IOS10 in M3. The M1 slice is **IOS0a–IOS8a**; no Android or server
application code.

Two hands-on device passes on 2026-12-11: round 1 found **eight UI/UX issues** in the
IOS0a–IOS7 slice — image caching, filter state and colours, the tab bar on detail, search recents,
Refresh Date, the delete confirmation and an empty share — and all eight are fixed. Round 2
re-tested those fixes and found **four follow-ups**, all fixed: the tab bar's late return (a UIKit
container, ADR 0023), the share now a `String` item plus a separate cover, the privacy policy
hosted on GitHub Pages and linked from the app, and the search removal confirmation moved onto the
row's control. Round 3, on the round-2 build, found **two follow-ups**: the bar returned early and
fast on a slow interactive pop (the shell is back on the SwiftUI `TabView` with an always-visible
bar and a pop on status change — implemented, awaiting its device pass and commit; ADR 0023
reversed) and the Pages deploy failed until Pages was enabled in the repository settings (done, no
code change).
**AND0** (Android) and **SER1** (sync service) have not started. The documents in
[`docs/`](docs/) are the source of truth.

---

## What it does

- **Search and add** — games via IGDB, books via Open Library.
- **Three shelves** — Not Started, In Progress, Finished, with a waterfall grid of covers.
- **Detail** — cover, description, story excerpts, metadata, status change, share, delete.
- **Filters and sort** — by category, and by date added or modified, ascending or descending.
- **Offline-first** — the collection lives in a local database; the app is fully usable in
  airplane mode and without ever touching the network.
- **Themes** — light, dark, or follow the system.
- **Export / import** — a readable JSON file that moves a collection between devices and
  platforms; importing replaces this device's collection with the file.
- **Optional sync** — an anonymous account, a sync key, QR pairing, and encrypted payloads.

## Field testing

The app is tested by hand in dedicated passes by the repository owner on a physical iPhone, and
what those turn up is written down — with the options and the decision — in one file per pass
under [`docs/qa/`](docs/qa/). Nothing in those files was filed by a tool: each entry is a person
using the app and noticing something.

[iOS round 1](docs/qa/ios-2026-12-11-m1-round-1.md) (2026-12-11, the IOS0a–IOS7 slice)
found eight issues:

| Area | What was found | Status |
|---|---|---|
| Collection | Covers take a visible beat to appear; large book covers are worst | fixed |
| Collection | The filter button signals "active" only by turning blue — the default tint | fixed |
| Detail | The tab bar keeps the old status after you change an item's status | fixed |
| Filter sheet | Category rows use a text grey as a card fill, in both themes | fixed |
| Search | Recent searches fill up with every prefix typed, not the finished query | fixed |
| Detail | "Refresh Date" behaves like a debug button, not a feature | fixed |
| Detail | The delete confirmation is bottom-anchored and can drop its Cancel button | fixed |
| Detail | Sharing to WhatsApp sends an empty message | fixed |

All eight are fixed. A second pass, [iOS round 2](docs/qa/ios-2026-12-11-m1-round-2.md), logged four
follow-ups from re-testing those fixes, all fixed: the tab bar's late return (a UIKit container,
ADR 0023), the share now a `String` item plus a separate cover, the privacy policy hosted on
GitHub Pages and linked from the app, and the search removal confirmation moved onto the row's
control. A third pass, [iOS round 3](docs/qa/ios-2026-12-12-m1-round-3.md), found the bar's return
out of step on a slow interactive pop — fixed by the SwiftUI shell again, an always-visible bar and
a status change that pops the detail.

## How it works

```mermaid
flowchart LR
  IOS["iOS<br/>SwiftUI · Liquid Glass · GRDB"]
  AND["Android<br/>Compose · M3 Expressive · Room"]
  CF["Edge tunnel<br/>TLS"]
  API["mosaic sync API<br/>TypeScript · Fastify"]
  PG[("Postgres")]
  OBJ[("Encrypted backups")]
  UP["IGDB · Open Library<br/>(device-direct)"]

  IOS -->|"ciphertext + sync key"| CF --> API --> PG
  AND -->|"ciphertext + sync key"| CF
  PG -->|"WAL archive"| OBJ
  IOS --> UP
  AND --> UP
```

Three deliberate choices shape everything:

1. **The devices are the source of truth.** The server is a convenient rendezvous, never a
   dependency. Every screen works with it switched off.
2. **The server is blind.** Items are AES-256-GCM encrypted on device; the service stores opaque
   blobs keyed by a hash of a sync key. Pairing relays a sealed box the server cannot open.
3. **One contract, many clients.** `shared/` defines the payload, the SQL DDL, deterministic item
   ids and merge rules. iOS, Android and the service are tested against the same fixtures, so the
   clients cannot silently diverge.

## Repository layout

```
mosaic-native/
├── ios/        SwiftUI app + MosaicCore package (models, store, networking; sync at IOS10)
├── android/    Jetpack Compose app (Hilt, Retrofit, Room)
├── server/     sync API (TypeScript, Fastify, Zod, Postgres)
├── shared/     contract: SQL schema, payload schema, fixtures (OpenAPI at SER1)
└── docs/       architecture, plans, parity, QA, publishing
```

## Documentation

| Document | Read it for |
|---|---|
| [`docs/STATUS.md`](docs/STATUS.md) | current phase, next action, sequencing rules |
| [`docs/architecture.md`](docs/architecture.md) | system diagram, repo layout, runtime topology, ADR index |
| [`docs/data-contract.md`](docs/data-contract.md) | payload envelope, DDL, deterministic ids, merge rules, export format |
| [`docs/ios-plan.md`](docs/ios-plan.md) | iOS implementation brief: decisions, phases, Liquid Glass UI, test plan |
| [`docs/android-plan.md`](docs/android-plan.md) | Android implementation brief: modules, Room, Retrofit, M3 Expressive |
| [`docs/parity.md`](docs/parity.md) | the 27 Flutter defects not to reproduce, mapped to the phases that test them |
| [`docs/qa/`](docs/qa/) | hands-on QA rounds, one file per platform and pass: options, decision, what shipped |
| [`docs/sync-service.md`](docs/sync-service.md) | sync protocol, crypto, threat model, accounts, quotas |
| [`docs/server-plan.md`](docs/server-plan.md) | server implementation brief: tasks, CI, acceptance gates |
| [`docs/publishing.md`](docs/publishing.md) | repo hygiene and the release audit |
| [`docs/licenses.md`](docs/licenses.md) | third-party libraries, assets and infrastructure Mosaic includes, with licences |
| [`docs/learning/`](docs/learning) | one note per finished phase: concepts covered and an exercise |
| [`docs/machine-setup.example.md`](docs/machine-setup.example.md) | template for the gitignored per-machine tool notes |
| [`AGENTS.md`](AGENTS.md) | rules for contributors and AI agents working in this repo |

## Principles

- Offline first; sync is a convenience and its absence is never an error.
- Accounts are anonymous and optional: no email, password or name.
- The sync key is the only credential. Lose it and the server copy is unreachable — the app says
  so before you create an account.
- No device list. Revocation is rotating the key, and the UI says that instead of pretending
  otherwise.
- Conflicts are never guessed. When two devices change the same item, you pick which version to
  keep, with the dates of both.
- Server data is deleted after 12 months of inactivity, with an in-app warning first.
- No analytics, no tracking, no third-party SDKs in the clients.

## Credentials

The iOS client reads `IGDB_CLIENT_ID`, `IGDB_CLIENT_SECRET` and `OPEN_LIBRARY_USER_AGENT` from
`.env` (gitignored) and embeds them at build time. A client secret inside a shipped binary is
extractable; that is accepted for this personal app. If it is ever distributed beyond personal
use, IGDB authentication moves behind a small proxy instead.

Device builds read the signing team from the gitignored `ios/Local.xcconfig` (see
[`docs/ios-plan.md`](docs/ios-plan.md) §4.3). The iOS app id is `app.mosaic-native.ios`; Android
uses `app.mosaic_native.android`, because Android ids allow no hyphens.

## Build and test

Only the iOS app exists today; `android/` and `server/` arrive with AND0 and SER1. A Mac needs
Xcode with the iOS 26 SDK, XcodeGen (`brew install xcodegen`) and one simulator named `iPhone 16e`
— create it with the command in [`docs/ios-plan.md`](docs/ios-plan.md) §4.3. Actual tool state per
machine belongs in the gitignored `.machine/<hostname>.md`.

```bash
# contract: fixtures, deterministic ids, DDL and display derivation (stdlib only)
python3 shared/scripts/verify_contract.py

# iOS: secrets first, then project generation, then the fast lane (no simulator)
(cd ios && ./scripts/generate-secrets.sh && xcodegen generate)
swift test --package-path ios/Packages/MosaicCore
xcodebuild -project ios/Mosaic.xcodeproj -scheme Mosaic \
  -destination 'platform=iOS Simulator,name=iPhone 16e' build
```

The Android and server commands are the contract in [`AGENTS.md`](AGENTS.md) §5; they start
working when those trees exist.

## Roadmap

| Track | Phases | Milestone |
|---|---|---|
| iOS | IOS0a–IOS11 | TestFlight after the M1 QA round; App Store after IOS9 |
| Sync service | SER1–SER9 | two devices converging |
| Android | AND0–AND9 | offline app, then sync |

## Licence

AGPL-3.0 — see [`LICENSE`](LICENSE). Copyright © 2026 Oriol Vilaró. The app is a derivative work
of the original Flutter project, so the same licence applies; the network-use clause is why the
service source lives here too. iOS builds are conveyed through Apple's services under the
additional permission in [`LICENSE-EXCEPTION`](LICENSE-EXCEPTION).

Product data comes from [IGDB](https://www.igdb.com/) (*Powered by IGDB*) and
[Open Library](https://openlibrary.org/). Their terms and attribution requirements apply.
