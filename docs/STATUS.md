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

**IOS8a is done: Settings, About, export and import.** The Settings tab is a real
`Features/Settings/*`: Appearance (White / Black / System), an About screen with the version,
"Powered by IGDB", Open Library, the AGPL licence, the shipped GRDB and Inter acknowledgement
texts and a local privacy statement, and a Data section. Export writes the §6 JSON through
`fileExporter` (`format`, `schemaVersion: 1`, tombstones included, no `rev`/`dirty`, no key);
import reads it through `.fileImporter` and **replaces the live collection with the file's live
set** in one transaction: absent rows are tombstoned, file tombstones are applied, a live file row
resurrects a local tombstone, nothing is hard-deleted, and any malformed item refuses the whole
file with the database untouched. The confirmation and result name added / replaced / removed;
a second import of the same file is a no-op. Device settings are never touched. `MosaicCore`
carries `CollectionFile` and `CollectionTransferring`; the importer executes the shared
`export/` vectors. The fast lane is green with **109 tests**; `xcodebuild build` is green, and the
last device pass ran **59 app unit tests and 10 UI tests** green, the About screen included. **IOS8
is split**: IOS8a (Settings, About, export/import) closes M1; IOS8b (danger zone, sync settings
polish, accessibility) comes after IOS10 in M3. The M1 slice is **IOS0a–IOS8a**; no Android or
server application code.

Two hands-on device passes on 2026-12-11: round 1 found **eight UI/UX issues** in the
IOS0a–IOS7 slice — image caching, filter state and colours, the tab bar on detail, search recents,
Refresh Date, the delete confirmation and an empty share — and all eight are fixed. Round 2
re-tested those fixes and found **four follow-ups**: the tab bar's late return, for which a UIKit
container is accepted (ADR 0023) but whose code is **stashed, not merged**; the share still
arriving as a `.txt`; the privacy policy, whose hosted page and in-app link are accepted but
**stashed**; and the search removal confirmation anchoring to the wrong row. Round 2's issue list
is closed (2026-12-12); the fixes start now.

## Next action

**M1 TestFlight cut.** Round 2's list is closed. Land **#1** (the UIKit shell, designed and stashed),
**#2** (the share must be a `String` item plus a separate cover), **#3** (the hosted policy page and
in-app link, stashed; enable Pages and paste the URL into App Store Connect when it lands) and
**#4** (a centred remove confirmation in search), do the visual pass (push/pop from every tab, share
a game and a book to WhatsApp, Messages and Notes; the filter sheet in both themes; a shelf in
airplane mode after a relaunch), then the external TestFlight prerequisites — test information, the
privacy-policy URL, App Privacy answers — and the first external build through Beta App Review.
**AND1** waits for AND0; **SER1** needs Node 22 and pnpm on the dev host.

## Tracks

| Track | Plan | Next task | Blocked by |
|---|---|---|---|
| Contract | `docs/data-contract.md` | — **export vectors done** (§8.2 fixtures + verifier); the replace rules are implemented by IOS8a, AND2 will execute the same vectors | — |
| iOS | `docs/ios-plan.md` §11 | **close round 2**, then land #1 (shell), #2 (share), #3 (publish the privacy page) and #4 (search confirmation); then the TestFlight cut (IOS8a done) | — |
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
