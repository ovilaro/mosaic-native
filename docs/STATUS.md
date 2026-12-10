# Status

Last updated: **2026-12-10**

**Phase IDs**

| Prefix | Track |
|---|---|
| `IOS` | iOS client — `IOS0a`, `IOS0b`, `IOS1` … `IOS11` |
| `AND` | Android client — `AND0` … `AND9` |
| `SER` | Sync service — `SER1` … `SER9` |
| `M` | Product milestones — `M1` … `M4` |

## Where the project is

**IOS5 is done: the collection feature.** `CollectionView` renders each status bucket as a masonry
shelf bound to the repository's scoped observation; a sort `Menu` (four orders with the ported SVG
glyphs), a filter sheet that tints the toolbar while active, real empty and filtered-empty states,
and `+` routing that carries the tab's target status into the search destination. Cards are solid
covers with the category ribbon, a scalable name overlay and one VoiceOver label each. A debug-only
seed (`-uiTestSeed`) drives UI tests for order, filters, per-bucket observation and Accessibility
XXXL. The fast lane is green with **76 tests**; `xcodebuild test` on the paired iPhone passes
**13 app unit tests and 7 UI tests**. The shared verifier is green (19 JSON files, 10 merge cases).
No search or detail screens yet (IOS6/IOS7), and no Android or server application code.

## Next action

**IOS6 — search feature** on iOS: `Features/Search/*`, replacing the IOS5 search placeholder with
the debounced concurrent IGDB/Open Library search, scopes, recents, paging and add/remove. **AND1**
waits for AND0; **SER1** needs Node 22 and pnpm on the dev host.

## Tracks

| Track | Plan | Next task | Blocked by |
|---|---|---|---|
| Contract | `docs/data-contract.md` | — **IOS0a done**: schema, payload schema, fixtures, verifier | — |
| iOS | `docs/ios-plan.md` §11 | **IOS6** — search feature (IOS5 collection done) | IOS3 (done) |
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
