# Third-party licences

Every third-party library, asset and piece of software Mosaic includes. Mosaic itself is
AGPL-3.0 (see [`LICENSE`](../LICENSE)); these components keep their own licences.

The rule is in [`AGENTS.md`](../AGENTS.md) §3: a dependency change updates this file in the same
change, and a component whose licence is incompatible with AGPL-3.0 distribution is a design
change, not a merge. Versions marked *planned* are confirmed when the owning phase adds them.

## iOS — shipped with the app

| Component | Version | Licence | Where | Notes |
|---|---|---|---|---|
| [GRDB.swift](https://github.com/groue/GRDB.swift) | 7.12.1 | MIT | `MosaicCore`, app binary | SQLite access; bundles SQLite (public domain). Licence text ships in the bundle. |
| [Inter](https://rsms.me/inter/) | 4.1 | SIL Open Font License 1.1 | app bundle fonts (400/500/600/700) | OFL text ships in the bundle. |

Licence texts that ship: `ios/Mosaic/Resources/Acknowledgements/GRDB-LICENSE.txt` and
`ios/Mosaic/Resources/Fonts/Inter-OFL.txt`.

## iOS — build and test only, not shipped

| Component | Version | Licence | Where |
|---|---|---|---|
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | 2.49.0 | MIT | generates `Mosaic.xcodeproj` |
| Swift toolchain and Swift Testing | 6.4.2 | Apache-2.0 with Runtime Library Exception | compiler, `MosaicCoreTests` |
| Xcode / iOS SDK | 27.2 | Apple proprietary | system frameworks; not redistributed |
| Homebrew | 7.0.20 | BSD-2-Clause | package manager |

## Android — planned (AND0+)

Expected licences; verify the exact version and licence when `gradle/libs.versions.toml` is
created, and replace *planned* with the real values.

| Component | Licence | Where |
|---|---|---|
| Kotlin and kotlinx (coroutines, serialization) | Apache-2.0 | language and libraries |
| AndroidX / Jetpack Compose | Apache-2.0 | UI and platform libraries |
| Hilt (Dagger) | Apache-2.0 | dependency injection |
| Retrofit, OkHttp | Apache-2.0 | HTTP |
| Room | Apache-2.0 | local database |
| Coil | Apache-2.0 | image loading |
| Gradle | Apache-2.0 | build |
| JUnit 4 | EPL-1.0 | tests only |
| Truth | Apache-2.0 | tests only |

## Server and infrastructure — planned (SER1+)

Expected licences; verify against `server/package.json` and `compose.yaml` when they land.

| Component | Licence | Where |
|---|---|---|
| Node.js 22 | MIT | runtime |
| TypeScript | Apache-2.0 | build |
| Fastify | MIT | HTTP server |
| Zod | MIT | boundary validation |
| `pg` (node-postgres) | MIT | Postgres client |
| `pino` | MIT | logging |
| `node-pg-migrate` | MIT | migrations |
| Vitest | MIT | tests |
| PostgreSQL | PostgreSQL License | database |
| Caddy | Apache-2.0 | TLS edge |
| Prometheus | Apache-2.0 | metrics |
| Docker base images (`node:22-*-slim`, distroless) | image-specific; Debian components and Apache-2.0 (distroless) | containers |

## Data sources — not software licences

| Source | Requirement |
|---|---|
| IGDB | Display **“Powered by IGDB”** with a link; IGDB terms apply. |
| Open Library | Attribution and a contact `User-Agent`; Open Library terms apply. |

## Shipping rules

- **Runtime components** ship their licence text in the app; build, test and infrastructure
  components are listed but not bundled.
- The iOS **About** screen (IOS8) renders the shipped acknowledgements from this file.
- A new dependency is added here **before or with** the change that introduces it, never afterwards.
- Prefer permissive licences (MIT, Apache-2.0, BSD, ISC, OFL). A copyleft or otherwise
  incompatible licence needs an explicit decision; it cannot slip in through a transitive
  dependency.
