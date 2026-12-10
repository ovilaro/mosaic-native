# IOS7 — detail feature

**Concepts covered.** A detail screen is a small state machine, not a boolean. `detail_state` is a
column (`pending`, `complete`, `failed`) and the screen has a matching phase (`loading`, `pending`,
`failed`, `complete`, `missing`); the view model only moves a row to `complete` after the write
succeeds, which is the fix for the Flutter defect that cleared its pending flag even when the fetch
failed (parity row 12). Loading runs in `.task`, never in `body` (parity row 13), and a failure moves
`detail_state` alone — `modified_at` is the user-facing date, so a network error must not reorder the
shelf. For a book, Open Library work and first edition are fetched with `async let`, so both requests
start before either is awaited; the documents are stored as raw `JSONValue` trees, so unknown
upstream fields survive, and `display` is recomputed once at write time. Everything is behind a
`BookDetailFetching` seam, so `swift test` exercises pending → complete, failed → retry, a missing
row and every action failure without a URLSession.

Sharing is a `Transferable` whose cover is prefetched when the screen opens: the image download is
raced against a 10 s timeout, downsampled to 1200 px through ImageIO and JPEG-encoded once, and the
share sheet then exports plain file writes. That split matters: a representation that performs
network I/O at export time can throw, and a throwing representation can take the whole share down
with it — including the text. So the screen picks between two values, a `.txt` + `.jpg` pair when the
prefetch succeeded and a text-only `.txt` otherwise; a missing, 404 or timed-out cover degrades to
text with no failed export (parity row 17). `AsyncImage` and the prefetch share `URLCache.shared`,
so the cover a card already displayed is not downloaded a second time. The status picker, Refresh Date, delete confirmation and
every error are store writes with typed failures; the picker reverts and an alert names the action if
the write fails. The grid gained a `NavigationLink`; moving the accessibility identifier from the card
to the link was the one surprise, because a link merges its label into a single element and the old
card identifier stopped being queryable — the seeded UI tests caught it immediately.

**Exercise.** In Airplane Mode, add a book from search and open it: confirm the failed-detail banner
and Retry, close the screen, reconnect, open it again and tap Retry, then sort by date modified and
check the item's date did not move until the details actually arrived. Share an item with no cover
and an existing cover whose URL returns 404: both must offer the text, and only the working cover may
produce a JPEG attachment.
