# IOS8a — Settings, About, export/import

**Concepts covered.** A backup format is a contract before it is a button. The export is the §6
envelope (`format`, `schemaVersion`, `exportedAt`, `items`) with only content and user-facing state
per row — status, the three dates, `detailState`, `deletedAt`, `payload` — and deliberately no
`rev`, no `dirty` and no sync key. Tombstones are included because a later merge needs them, yet
counts are reported for the live shelf. Import is not a merge: the file the user chose is
authoritative, so the rules live in one table in `data-contract.md` §6 and are applied in one
transaction. A live file row inserts, overwrites or resurrects; a file tombstone tombstones a live
row; a live row the file does not mention is tombstoned; a local tombstone the file does not
mention is left alone, because dropping it would resurrect the item on the next sync. Nothing is
ever hard-deleted. Validation runs before the transaction, so a wrong `format`, an unknown
`schemaVersion`, an invalid payload, a duplicate id or an `id` that is not `UUIDv5(category,
apiId)` refuses the whole file and leaves the database untouched. Two details make the UX honest:
the confirmation computes added / replaced / removed from the same `ImportSummary` the store will
return, and rows whose content already matches are skipped, so importing the same file twice
changes not even `updated_at`. Device settings are a separate store and never enter the file.
Two normalisations keep the file and the store from ever disagreeing: `display` is a derived
cache, so it is re-derived from the payload at decode instead of being trusted, and timestamps are
truncated to whole seconds at both boundaries — an export is readable and diffable, and importing
the same file twice compares equal. A file with no live items is refused in both directions: an
empty or tombstone-only collection is not a backup, and importing one would wipe the shelf.

The screen side is SwiftUI's document plumbing: `FileDocument` built directly from the encoded
bytes, `fileExporter`, and `fileImporter` with a security-scoped read. The file-specific
`CollectionFileError` maps to copy that always says *nothing was changed*. About reads the shipped
GRDB and Inter licence texts from the bundle instead of copying them into code, so the screen and
the files that ship cannot drift; the privacy statement is local until IOS11 hosts the pages.
`PrivacyInfo.xcprivacy` needed no new API declaration: settings still use only the app's own
`UserDefaults` (reason `CA92.1`), and a document picker is not a declared-API category. One UI-test
surprise: a `Link` inside a `Form` is not a `Button` to XCUITest, even with an accessibility
identifier, so the About test queries it as any descendant; the screen was never wrong.

**Exercise.** Export a seeded collection, open the JSON and change one item's `status` (and its
`modifiedAt`), then import it and confirm the shelf follows the file. Now break one `id` so it no
longer equals `UUIDv5(category, apiId)`: the import must refuse the whole file and the collection
must be exactly as before. Finally import the same, valid file twice and confirm the second import
reports `0 added, 0 replaced, 0 removed`.
