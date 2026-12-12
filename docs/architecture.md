# Mosaic — Architecture

One product, three clients-to-be, one contract. This document is the map: what runs where, why
it is shaped that way, and which decisions are recorded (and why they were made).

Companion documents:

| Document | Contents |
|---|---|
| `docs/data-contract.md` | payload envelope, SQLite/Room DDL, deterministic identity, merge rules, export format |
| `docs/ios-plan.md` | iOS implementation brief (SwiftUI, GRDB, phases, tests) |
| `docs/sync-service.md` | sync API spec (crypto, accounts, pairing, quotas, deployment) |
| `docs/server-plan.md` | server implementation brief (tasks SER1–SER9, CI, acceptance gates) |
| `docs/android-plan.md` | Android implementation brief (modules, Room, Retrofit, phases AND0–AND9) |
| `docs/parity.md` | Flutter defects not to reproduce, with the phase that tests each |
| `docs/licenses.md` | every third-party component, its licence and where it ships |
| `docs/adr/` | one file per decision (the index below is canonical; files are added as decisions are recorded) |

---

## 1. System

```mermaid
flowchart LR
  subgraph devices["Devices (offline-first)"]
    IOS["iOS app<br/>SwiftUI · GRDB · MosaicCore"]
    AND["Android app<br/>Compose · Room"]
  end

  subgraph edge["Edge"]
    CF["Cloudflare Tunnel<br/>TLS termination · DDoS absorb · IP hiding"]
  end

  subgraph host["Linux host — Docker Compose"]
    CADDY["Caddy<br/>reverse proxy · headers · timeouts"]
    API["mosaicd<br/>Node + Fastify"]
    PG[("Postgres<br/>items · accounts")]
    OBS["Prometheus + Grafana<br/>+ node_exporter"]
  end

  OBJ[("Object storage<br/>WAL archive + dumps")]

  subgraph upstream["Upstream APIs (read-only, device-direct)"]
    IGDB["IGDB v4"]
    OL["Open Library"]
    CDN["Cover CDNs"]
  end

  IOS -->|"HTTPS · bearer sync key · ciphertext"| CF --> CADDY --> API --> PG
  AND -->|"HTTPS · bearer sync key · ciphertext"| CF
  API --> OBS
  PG -->|"WAL / pg_dump"| OBJ
  IOS -->|"search · detail"| IGDB
  IOS --> OL
  IOS -.->|covers| CDN
  AND --> IGDB
  AND --> OL
  AND -.->|covers| CDN
```

Key properties:

1. **The server is optional.** Every client is fully functional offline and without an account.
   Sync is a convenience, never a dependency, and its absence produces no error UI.
2. **The server is blind.** Item payloads are encrypted on the device; the service stores opaque
   blobs keyed by a hash of a client-generated sync key. A server compromise leaks no collection
   content.
3. **Upstream APIs are device-direct.** IGDB/Open Library are called by the apps, not proxied.
   That keeps the service tiny, avoids storing other people's credentials, and matches the
   existing Flutter behaviour.
4. **One contract, many clients.** `shared/` is the single source of truth for the payload,
   DDL, merge rules and OpenAPI document. A change there is one reviewed diff.

---

## 2. Repositories and layout

Single monorepo:

```
mosaic-native/
├── .env / .env.example            # API keys (gitignored) + user agent
├── .github/workflows/             # ios.yml · android.yml · server.yml · contract.yml (path-filtered)
├── docs/                          # this file, plans, ADRs, runbooks, learning notes
├── shared/                        # contract: openapi.yaml, schema.sql, item.schema.json,
│                                  # fixtures/
├── ios/
│   ├── project.yml                # XcodeGen (the .xcodeproj is generated + gitignored)
│   ├── Packages/MosaicCore/       # Swift package: models, store, networking, sync, settings
│   ├── Mosaic/                    # SwiftUI app target
│   ├── MosaicTests/  MosaicUITests/
│   └── scripts/                   # generate-secrets.sh, bootstrap.sh
├── android/                       # Compose app, Room, same contract
└── server/                        # TypeScript sync service
    ├── src/{app,routes,db,auth,quota,crypto,telemetry}/
    ├── migrations/                # forward-only SQL (node-pg-migrate)
    ├── test/                      # vitest + real Postgres
    ├── Dockerfile · compose.yaml  # node:22 distroless, multi-arch
    └── deploy/                    # Caddyfile, compose overrides, backup.sh, runbooks
```

Why one repo: the contract evolves with its consumers, CI can run cross-language contract tests
in a single workflow, and a reviewer sees the whole system. Deploy independence is preserved by
path-filtered workflows and independent tags (`ios/v1.0.0`, `android/v1.0.0`, `api/v1.0.0`).

---

## 3. Runtime topology

| Environment | Capacity class | Purpose |
|---|---|---|
| Local (laptop) | macOS or Windows + Node 22 | editing and unit tests; Docker optional |
| Dev host | 2 vCPU / 4–8 GB class, SSD | Postgres + API via compose, reached **only** over an SSH tunnel; k6 and restore drills |
| Production | 2 vCPU / 4–8 GB VPS, SSD | the public service, on an economical host chosen at SER8–SER9 |

The dev host is private and may be wiped at any time; production is a different machine with
different data and secrets. Promoting a build is a restore drill, not a `git pull` onto the dev box.

Hardware, provider, hostnames and network details are deliberately **not** recorded here: they
live in a private ops note, and this repository stays publishable as-is. See
[`publishing.md`](publishing.md) for the rules and the release audit.

**Performance budget is calibrated on the weaker class** (2 vCPU): p95 < 150 ms for
`PUT /v1/state` with 300 items, < 1% idle CPU, Postgres `shared_buffers` 512 MB. Publishing
`linux/amd64` and `linux/arm64` images keeps any host a drop-in replacement.

---

## 4. Layers

### 4.1 iOS

```
SwiftUI views (Features/)
  ↕ @Observable view models (MainActor)
MosaicCore
  ├── Models        value structs, Codable, deterministic ids, display snapshots
  ├── Store         GRDB DatabasePool + ItemRepository (the only writer)
  ├── Networking    URLSession clients, rate limiters (actors), SearchService, ImageLoader
  ├── Sync          SyncProvider → NoopSync | MosaicSync (crypto, CAS retry)
  └── Settings      UserDefaults-backed, injected
```

`MosaicCore` imports no SwiftUI/UIKit, so `swift test` runs on macOS in seconds and the layer is
reusable as a mental model for Android.

### 4.2 Server

```
Fastify + Zod (HTTP, OpenAPI generated) → db (pg, plain SQL) → Postgres
        ├── auth   (SHA-256 key hash lookup, rate limit)
        ├── quota  (items, bytes, requests)
        ├── crypto (never decrypts; validates sizes and enc tag only)
        └── telemetry (pino + Prometheus + OTel traces)
```

Handlers are thin and validated by Zod schemas that also generate `shared/openapi.yaml`. The
interesting logic is one compare-and-swap transaction on `account.rev`, plus the atomic
single-use claim on `pair_mailbox`. There is no ORM: SQL stays visible, which is also the
transferable skill.

Runtime requirements (stated, not tied to any machine): **Node 22 LTS**, **Postgres 17**, Linux
host of the 2 vCPU class, x86-64-v2 or arm64.

---

## 5. Data flows

**Add an item.** Search (device → IGDB/OL) → `Item` value + derived `display` → `INSERT` with
deterministic `id`, `updated_at = now`, `dirty = 1` → GRDB observation pushes the new row to the
grid.

**Open a book's detail.** `detail_state = pending` → fetch `/works` + `/books` (rate-limited,
cancellable) → merge into payload → recompute `display` → `UPDATE` → `complete` (or `failed`
with retry).

**Sync.** `GET /v1/state?since=rev` → decrypt + merge (server-rev rules; a dirty row meeting a
newer remote row queues for a user decision, `data-contract.md` §5.1) → apply locally →
`PUT /v1/state {baseRev, items}` → `200` or `409` (re-merge, retry ≤ 3 with jitter). Payloads
are encrypted before sending and decrypted after receiving.

---

## 6. Cross-cutting rules

- **Errors are states, not crashes.** No force-unwraps on API data; every async path has a
  user-visible failure mode and a retry where retry is meaningful.
- **Time.** Server receipt order is the authority for conflict resolution; device clocks are
  only for user-facing sort and for the dates shown when a conflict is queued for the user.
- **Logging.** iOS: `os.Logger` with subsystem `app.mosaic-native.ios`. Server: structured JSON
  with request id, never payload content, never the sync key.
- **Privacy.** No analytics, no tracking, no personal accounts: no email, name or password. The
  server sees a random hash, a ciphertext size and IPs (7-day retention). Declared in the privacy
  page and the App Store privacy manifest.
- **Licence.** AGPL-3.0 across app and service; the network-use clause means the running service
  must offer its source, which is satisfied by the public repo.

---

## 7. ADR index

Each decision is one page at `docs/adr/NNNN-title.md`, written when it is recorded or revisited;
the index below is canonical until then.

| # | Decision | Core rationale |
|---|---|---|
| 0001 | SwiftUI, no UIKit screens | every screen is a first-party SwiftUI shape; UIKit only as the documented grid fallback |
| 0002 | iOS 26+, iPhone only, Liquid Glass chrome | one visual path, system glass APIs, no iPad two-pane scope |
| 0003 | GRDB/SQLite over SwiftData | explicit schema/migrations, macOS-testable core, and SwiftData+CloudKit cannot reach Android |
| 0004 | Deterministic ids (`UUIDv5`) | two devices adding the same book offline converge without a merge queue |
| 0005 | Document payload + typed columns | lossless API storage, one sync unit, no migration per upstream field |
| 0006 | Own sync API over Firebase/CloudKit/file | keeps anonymous accounts, no vendor, and teaches the protocol |
| 0007 | Sync key + client-side encryption | no credentials to phish; server compromise leaks nothing |
| 0008 | Postgres over SQLite | learning value (locks, transactions, WAL archiving) at negligible ops cost |
| 0009 | TypeScript + Fastify over Go | chosen for ecosystem/learning; Zod → OpenAPI keeps one contract; Node runs on x86-64-v2 or arm64 |
| 0010 | Compose on one host, not Kubernetes | one service, three endpoints; K8s would teach nothing useful here |
| 0011 | Snapshot + `baseRev` CAS before deltas | smallest correct protocol; deltas are additive later |
| 0012 | No ORM: `pg` + plain SQL | SQL stays visible; the transferable skill |
| 0013 | Server rev decides every automatic case | device clocks are unreliable and receipt order is monotonic; genuine conflicts queue for the user (ADR 0021) |
| 0014 | Deliberate exclusions | no K8s, no microservices, no GraphQL/gRPC, no multi-region, no SSO |
| 0015 | Optional anonymous accounts | no email/password; account UUID + key hash; consent screen at creation |
| 0016 | Blind-mailbox pairing | secret lives only in the QR; the server relays a sealed box it cannot open |
| 0017 | 12-month retention with warning | bounded storage; warned at creation and 30 days before |
| 0018 | No device list; rotation is revocation | honest about shared-key reality; avoids a subsystem that cannot revoke anything |
| 0019 | Platform-native expression | same IA; iOS Liquid Glass, Android Material 3 Expressive |
| 0020 | Private dev host, economical VPS for production | exercises the real deployment path without exposing a home network; dev and prod stay separate |
| 0021 | Conflicts queue for the user; server `rev` governs everything automatic | a dirty row meeting a newer remote row is staged, not guessed; nothing is silently lost or overwritten |
| 0022 | AGPL-3.0 stays; Apple distribution under a section 7 permission | external TestFlight is conveyance, the source is already public, and the permission removes the Apple-terms conflict without a relicence |
| 0023 | UIKit root container, SwiftUI screens — **reversed in round 3** | the container let the navigation controller own the push, so the bar followed the interactive gesture (`hidesBottomBarWhenPushed`), and every screen stayed SwiftUI; the owner disliked the bar's fade on a slow interactive pop, so the shell is the SwiftUI `TabView` again with an always-visible bar and a pop on status change (QA round 3, option c) |

---

## 8. Non-goals (v1)

- Accounts, profiles, sharing between people.
- Web or macOS client.
- Push notifications, background sync guarantees.
- Collaboration (CRDT/field-level merge).
- Full-text or semantic search on the server (it cannot read the data).
- Moderation, public discovery, social features.

---

## 9. Verification strategy

| Layer | Tool | Where it runs |
|---|---|---|
| Domain, store, networking | Swift Testing, `swift test` | macOS, seconds |
| UI + view models | XCTest + 1 XCUITest smoke | iOS simulator, CI |
| Server units + CAS | `vitest` + `fastify.inject()` | CI |
| DB integration | real Postgres in compose | CI |
| Contract | OpenAPI lint + `shared/fixtures/merge/` vectors executed by **both** clients | CI |
| Conflict decisions | queue + keep-local / keep-remote cases from `shared/fixtures/merge/`, then two simulators | CI + manual |
| Pairing / accounts | create, rotate, delete, TTL, single-use claim, wrong-secret | CI + two simulators |
| End-to-end | two simulators + local server | manual, recorded in `docs/qa/` |
| Load | k6 profile against the dev host | before deploys |
| Disaster recovery | restore drill from object storage | monthly, logged in `server/deploy/runbooks/restore.md` |

The contract tests are the load-bearing ones: they are what makes "three clients, one protocol"
a fact rather than a claim.
