# Status

Last updated: **2026-12-09**

**Phase IDs**

| Prefix | Track |
|---|---|
| `IOS` | iOS client — `IOS0a`, `IOS0b`, `IOS1` … `IOS11` |
| `AND` | Android client — `AND0` … `AND9` |
| `SER` | Sync service — `SER1` … `SER9` |
| `M` | Product milestones — `M1` … `M4` |

## Where the project is

**IOS0a is done: the shared contract exists.** `shared/` holds the canonical DDL
(`schema.sql`), the payload envelope schema (`item.schema.json`), the identity, API and merge
fixtures, and `shared/scripts/verify_contract.py` (green: 18 JSON files, 10 merge cases, DDL and
display checks). No client or server application code exists yet. The last IOS0a gate line — a
stub test in each client that reads the shared fixtures — lands with IOS1/AND1, where those test
suites are born.

## Next action

**IOS0b** (iOS scaffold) and **AND0** (Android scaffold) in parallel, on separate machines; the
trees never overlap. **IOS1** and **AND1** (models and payload) follow against the shared fixtures,
not against each other.

## Tracks

| Track | Plan | Next task | Blocked by |
|---|---|---|---|
| Contract | `docs/ios-plan.md` §11 | **IOS0a** — done: schema, payload schema, fixtures, verifier | nothing |
| iOS | `docs/ios-plan.md` §11 | **IOS0b** — XcodeGen, `MosaicCore`, secrets, design system | nothing (IOS1 needs IOS0a, done) |
| Android | `docs/android-plan.md` §12 | **AND0** — Gradle, modules, theme, CI | nothing (AND1 needs IOS0a, done) |
| Sync service | `docs/server-plan.md` §7 | **SER1** — scaffold, Postgres, health endpoints on the dev host | Node 22 + pnpm on a laptop; dev host with Docker |

## Sequencing rules

**This section is canonical.** The phase graphs inside the plans are summaries; if they disagree
with this file, fix the plans.

- **IOS0a first.** Both clients execute the same fixtures; without them, "parallel" means two
  incompatible implementations.
- **AND1 does not wait for IOS1.** It waits for IOS0a. The contract and its fixtures are the
  authority, not the iOS code.
- **IOS10 waits for service SER1–SER3** (state + CAS exist before the client can be tested).
- **IOS1 and AND1 may run at the same time** on different machines; the trees never overlap.
- Two parallel tracks is the realistic limit for one reviewer; three is not.

## Machines

- **macOS laptop** → `ios/` (Xcode is macOS-only), plus Android/server if convenient.
- **Windows PC** → `android/` and `server/`.
- **Dev host** (private Linux box) → Postgres + API for development, reached **only** through an
  SSH tunnel. It is not production and may be wiped. See `docs/server-plan.md` §4.1.
- Production is a separate, economical VPS chosen at milestone SER8–SER9.
- Per-machine tool state lives in `.machine/<hostname>.md` (gitignored); template in
  `docs/machine-setup.example.md`. Never commit it.

## Credentials

The repository root needs `.env` with `IGDB_CLIENT_ID`, `IGDB_CLIENT_SECRET` and
`OPEN_LIBRARY_USER_AGENT`. It is gitignored and must never be committed. If it is missing on a
machine, copy `.env.example` and fill it in.

## Decisions that are already made

Do not reopen these without an ADR and an update to the owning document:

- iOS 26 + SwiftUI + Liquid Glass on chrome only; iPhone-only v1.
- Android: Compose + Material 3 Expressive, Hilt, Retrofit, Room, light multi-module.
- GRDB/SQLite locally with a canonical JSON payload; deterministic UUIDv5 ids.
- Optional anonymous accounts; zero-knowledge payload encryption; QR pairing via a blind mailbox.
- No device list: rotation is revocation.
- Conflicts are never auto-resolved: a dirty row meeting a newer remote row queues for a user
  decision (both dates shown); automatic cases use server `rev`. Tombstones upload stub payloads
  and only live rows count toward quotas.
- Server deletes inactive accounts after 12 months, with an in-app warning.
- TypeScript + Fastify + Zod + Postgres, plain SQL, no ORM.
- Private dev host for development; economical VPS for production (ADR 0020).
- Demo slice first: TestFlight after IOS7, before the service.

## Keeping this file honest

Update it at the end of every phase: one line for the finished task, one line for the next action,
and bump the date. Those status lines must match the plans; if they drift, the plans win — fix this
file in the same change. (The sequencing rules above are the exception: they are canonical, so a
plan that disagrees with them is the one to fix.)
