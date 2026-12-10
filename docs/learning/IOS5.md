# IOS5 — collection feature

**Concepts covered.** One bucket, one observation: `CollectionViewModel` subscribes to
`ItemRepository.observe(status:categories:order:)`, and the view's `.task(id:)` keyed on the sort
order, the enabled categories and a retry token is what re-scopes it. SwiftUI cancels the old
stream and the previous shelf stays visible until the new query yields, so changing a filter never
flashes an empty grid. The store still does the filtering and sorting in SQL; the view model only
maps its three states plus the filter flag into five presentations (`loading`, `failed`, `empty`,
`filteredEmpty`, `grid`). The grid is the custom `MasonryLayout` from IOS0b: columns follow the
300 pt rule (`max(2, ceil(width / 300))`), and every card is a solid surface — `AsyncImage` cover at
its real aspect ratio, a category ribbon, and the name on the `#21252999` scrim with an unbounded
scalable label, so Dynamic Type XXXL grows the overlay instead of clipping it. Toolbar chrome is
native glass: a `Menu` with an inline `Picker` shows four ported SVG glyphs and a checkmark on the
current order, while the filter button tints accent whenever a category is hidden. Accessibility is
part of the card contract: children are ignored and each card exposes one element with name,
category and short description, which the seeded UI tests assert. The `-uiTestSeed` path is
debug-only and opens a throwaway database, so UI tests are deterministic without touching a real
collection.

**Exercise.** Run the app on the device at the largest accessibility text size, then again with
VoiceOver on the Not Started shelf: open the filter sheet with both categories off, read the
filtered-empty state, restore the filters, and change the sort order with VoiceOver focus in the
toolbar. Fix any clipped overlay, ambiguous button label or lost focus before calling the shelf
done.
