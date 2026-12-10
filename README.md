# Mosaic

A local-first catalog for your games and books. Native **iOS** and **Android** clients, an
optional **end-to-end encrypted** sync service, and no account required.

Search IGDB and Open Library, add a game or book to *Not Started*, *In Progress* or *Finished*,
browse a masonry shelf of cover art, and keep everything on your device. Sync is opt-in: your
collection is encrypted on the device before it is uploaded, and the server cannot read it.

**Status:** the shared contract (**IOS0a**), the iOS scaffold (**IOS0b**), the iOS models and
payload (**IOS1**), the local store (**IOS2**), the network layer (**IOS3**), the app shell
(**IOS4**), the collection shelf (**IOS5**), search (**IOS6**) and detail (**IOS7**) are done. The
app builds, the package's 88 tests pass, and the iOS app passes 43 unit tests and 9 UI tests on a
physical iPhone. The M1 TestFlight slice (IOS0a–IOS7) is complete; next is **IOS8** (settings,
About, export/import, accessibility polish). **AND0** (Android) and **SER1** (sync service) have
not started. The documents in [`docs/`](docs/) are the source of truth.

---

## What it does

- **Search and add** — games via IGDB, books via Open Library.
- **Three shelves** — Not Started, In Progress, Finished, with a waterfall grid of covers.
- **Detail** — cover, description, story excerpts, metadata, status change, share, delete.
- **Filters and sort** — by category, and by date added or modified, ascending or descending.
- **Offline-first** — the collection lives in a local database; the app is fully usable in
  airplane mode and without ever touching the network.
- **Themes** — light, dark, or follow the system.
- **Export / import** — a readable JSON file that moves a collection between devices and platforms.
- **Optional sync** — an anonymous account, a sync key, QR pairing, and encrypted payloads.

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
└── docs/       architecture, plans, parity, publishing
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
| [`docs/sync-service.md`](docs/sync-service.md) | sync protocol, crypto, threat model, accounts, quotas |
| [`docs/server-plan.md`](docs/server-plan.md) | server implementation brief: tasks, CI, acceptance gates |
| [`docs/publishing.md`](docs/publishing.md) | repo hygiene and the pre-public audit |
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
| iOS | IOS0a–IOS11 | TestFlight build after IOS7; App Store after IOS9 |
| Sync service | SER1–SER9 | two devices converging |
| Android | AND0–AND9 | offline app, then sync |

## Licence

AGPL-3.0 — see [`LICENSE`](LICENSE). The app is a derivative work of the original Flutter
project, so the same licence applies; the network-use clause is why the service source lives here
too.

Product data comes from [IGDB](https://www.igdb.com/) (*Powered by IGDB*) and
[Open Library](https://openlibrary.org/). Their terms and attribution requirements apply.
