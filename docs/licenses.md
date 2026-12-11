# Third-party licences

Every third-party library, asset and piece of software Mosaic includes. Mosaic itself is
AGPL-3.0 (see [`LICENSE`](../LICENSE)); these components keep their own licences.

The rule is in [`AGENTS.md`](../AGENTS.md) §3: a dependency change updates this file in the same
change, and a component whose licence is incompatible with AGPL-3.0 distribution is a design
change, not a merge. Versions marked *planned* are confirmed when the owning phase adds them.

## iOS — shipped with the app

| Component | Version | Licence | Where | Notes |
|---|---|---|---|---|
| [GRDB.swift](https://github.com/groue/GRDB.swift) | 7.12.1 | MIT | `MosaicCore`, app binary | Uses system SQLite (public domain). Licence text ships in the bundle. |
| [Inter](https://rsms.me/inter/) | 4.001 (release 4.1) | SIL Open Font License 1.1 | app bundle fonts (400/500/600/700) | OFL text ships in the bundle. |
| Bundled art: app icon, cover/thumb placeholders, four sort SVGs | — | AGPL-3.0 | app bundle | Same licence as Mosaic; copied from `../mosaic`. |

Licence texts that ship: `ios/Mosaic/Resources/Acknowledgements/GRDB-LICENSE.txt` and
`ios/Mosaic/Resources/Fonts/Inter-OFL.txt`.

## iOS — build and test only, not shipped

| Component | Version | Licence | Where |
|---|---|---|---|
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | 2.49.0 | MIT | generates `Mosaic.xcodeproj` |
| Swift toolchain and Swift Testing | 6.4.2 | Apache-2.0 with Runtime Library Exception | compiler, `MosaicCoreTests` |
| Xcode / iOS SDK | 27.2 | Apple proprietary | system frameworks; not redistributed |
| Homebrew | 7.0.20 | BSD-2-Clause | package manager |
| Python 3 | 3.9+ | PSF-2.0 | `shared/scripts/verify_contract.py` |

## Android — planned (AND0+)

Expected licences; verify the exact version and licence when `gradle/libs.versions.toml` is
created, and replace *planned* with the real values.

| Component | Version | Licence | Where |
|---|---|---|---|
| Kotlin and kotlinx (coroutines, serialization) | 2.4.20 | Apache-2.0 | language and libraries |
| Android Gradle Plugin | 9.3.1 | Apache-2.0 | build |
| Gradle | 9.5 | Apache-2.0 | build |
| OpenJDK | 17 | GPL-2.0 with Classpath Exception | build toolchain |
| AndroidX / Jetpack Compose | planned | Apache-2.0 | UI and platform libraries |
| Hilt (Dagger) | planned | Apache-2.0 | dependency injection |
| KSP | planned | Apache-2.0 | Room/Hilt processing |
| Retrofit, OkHttp | planned | Apache-2.0 | HTTP |
| Room | planned | Apache-2.0 | local database |
| Coil | planned | Apache-2.0 | image loading |
| JUnit 4 | planned | EPL-1.0 | tests only |
| Truth | planned | Apache-2.0 | tests only |
| Turbine | planned | Apache-2.0 | coroutine tests |
| Robolectric | planned | MIT | UI tests |
| MockWebServer | planned | Apache-2.0 | HTTP tests |

## Server and infrastructure — planned (SER1+)

Expected licences; verify against `server/package.json` and `compose.yaml` when they land.
Grafana and k6 are AGPL-3.0 and stay separate from the shipped clients.

| Component | Version | Licence | Where |
|---|---|---|---|
| Node.js | 22 | MIT | runtime |
| TypeScript | planned | Apache-2.0 | build |
| Fastify | planned | MIT | HTTP server |
| Zod | planned | MIT | boundary validation |
| `pg` (node-postgres) | planned | MIT | Postgres client |
| `pino` | planned | MIT | logging |
| `node-pg-migrate` | planned | MIT | migrations |
| Vitest | planned | MIT | tests |
| pnpm | planned | MIT | package manager |
| Biome | planned | MIT | lint and format |
| tsx | planned | MIT | dev runner |
| PostgreSQL | planned | PostgreSQL License | database |
| Caddy | planned | Apache-2.0 | TLS edge |
| Prometheus | planned | Apache-2.0 | metrics |
| Grafana | planned | AGPL-3.0 | dashboards |
| k6 | planned | AGPL-3.0 | load tests |
| pgBackRest | planned | MIT | backups |
| cloudflared | planned | Apache-2.0 | edge tunnel |
| Docker Compose | planned | Apache-2.0 | orchestration |
| Docker base images (`node:22-*-slim`, distroless) | planned | image-specific; Debian components and Apache-2.0 (distroless) | containers |

## Data sources — not software licences

| Source | Requirement |
|---|---|
| IGDB | Display **“Powered by IGDB”** with a link; IGDB terms apply. |
| Open Library | Attribution and a contact `User-Agent`; Open Library terms apply. |

## Shipping rules

- **Runtime components** ship their licence text with the product: the app bundles GRDB and Inter,
  and the server image carries its runtime notices in `/licenses` (SER9).
- The **About** screens (iOS IOS8a, Android AND8) render the shipped acknowledgements from this
  file.
- The app itself is AGPL-3.0. iOS builds distributed through TestFlight or the App Store are
  conveyed under the section 7 additional permission in
  [`LICENSE-EXCEPTION`](../LICENSE-EXCEPTION); it changes no component licence and keeps the source
  obligation in place.
- A new dependency is added here **before or with** the change that introduces it, never afterwards.
- Prefer permissive licences (MIT, Apache-2.0, BSD, ISC, OFL). A copyleft or otherwise
  incompatible licence needs an explicit decision; it cannot slip in through a transitive
  dependency. Grafana and k6 are AGPL-3.0 and run as separate infrastructure/test components; the
  service source is public under the same licence.
