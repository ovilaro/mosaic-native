# Status

Last updated: **2026-12-11**

**Phase IDs**

| Prefix | Track |
|---|---|
| `IOS` | iOS client — `IOS0a`, `IOS0b`, `IOS1` … `IOS8a`, `IOS8b`, `IOS9` … `IOS11` |
| `AND` | Android client — `AND0` … `AND9` |
| `SER` | Sync service — `SER1` … `SER9` |
| `M` | Product milestones — `M1` … `M4` |

## Where the project is

**IOS7 is done: detail.** A card pushes `DetailView`: inline title, solid cover card, short
description, glass segmented status picker, "Refresh Date" with an info popover, summary, story
sections and the 1:2 metadata table. A book stored `pending` fetches its Open Library work and first
edition concurrently in `.task`; success stores both documents verbatim and recomputes `display`,
failure keeps the search-derived content with a Retry and moves only `detail_state` (the user-facing
date does not jump). Status, refresh, share and delete surface typed failures; delete asks for
confirmation, tombstones the row and pops. `ItemShare` prefetches the cover (10 s timeout,
downsampled to a 1200 px JPEG) and shares it with a `.txt` (name, short description, summary, book
link); a missing or failing cover shares text only, never a failed export. The fast lane is green
with **88 tests**; `xcodebuild test` on the paired iPhone passes **43 app unit tests and 9 UI
tests**. The shared verifier is green (23 JSON files, 10 merge cases, 4 export vectors). **IOS8 is
split**: IOS8a
(Settings, About, export/import) closes M1; IOS8b (danger zone, sync settings polish, accessibility)
comes after IOS10 in M3. The M1 slice is **IOS0a–IOS7 + IOS8a** and IOS8a is the next task; no
Android or server application code.

A hands-on device pass on 2026-12-11 found **eight UI/UX issues** in the IOS0a–IOS7 slice — image
caching, filter state and colours, the tab bar on detail, search recents, Refresh Date, the delete
confirmation and an empty share. They are logged in [`docs/qa/`](qa/) with the options considered
and a decision each. IOS8a ships first; the fixes follow, and new findings join the same round.

## Next action

**IOS8a — Settings, About, export/import** on iOS: a real `Features/Settings/*`, the §6 export
file, replace-on-import with strict all-or-nothing validation, the shared `export/` fixtures and
the acknowledgement/privacy audit ([`ios-plan.md`](ios-plan.md) §11). Then the **M1 QA round 1**
fixes ([`docs/qa/`](qa/)), then the **M1 TestFlight cut**. **AND1** waits for AND0; **SER1** needs
Node 22 and pnpm on the dev host.

## Tracks

| Track | Plan | Next task | Blocked by |
|---|---|---|---|
| Contract | `docs/data-contract.md` | — **export vectors done** (§8.2 fixtures + verifier); the replace rules land with IOS8a/AND2 | — |
| iOS | `docs/ios-plan.md` §11 | **IOS8a** — Settings, About, export/import (IOS7 detail done) | IOS7 (done) |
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
- **IOS8b waits for IOS10.** Its danger-zone copy names the synced scope and must be refused while
  a conflict decision is pending, and its accessibility audit must cover the sync screens.
- **The M1 cut goes out after IOS8a and the QA round.** IOS8a is part of M1; the round's fixes
  close the slice.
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
