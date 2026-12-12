# IOS4 — app shell

**Concepts covered.** One composition root instead of singletons: `AppEnvironment` opens the
GRDB store, builds the repository, settings, both API clients, the search service and the image
loader, then injects itself (and the observable settings) through SwiftUI's environment. The app
has an explicit lifecycle: `loading → ready | failed`, `MosaicApp` owns that state, and a thrown
`AppDatabase` error becomes a Retry screen — a missing or unopenable store never crashes and never
shows a blank window. `-mosaicDatabasePath` exists only in debug builds, so the failure path can be
exercised in a UI test without touching the real collection. The four tabs each own a navigation
stack, and the theme preference is read from the `@Observable` settings store so the screen
appearance follows White/Black/System. All copy sits in `Strings.swift` for a future String
Catalog.

IOS4 built that shell as a SwiftUI `TabView`. QA round 2 #1 replaced it with a UIKit
`UITabBarController` (ADR 0023) so the bar would follow the interactive push; on a slow swipe the
bar's fade still finished early, the owner disliked it, and round 3 reversed the decision: the
shell is the `TabView` described above again, the bar stays visible on every screen, and a status
change pops the detail so the bar never highlights a shelf the item has left. The lesson: owning
the container fixes *whether* the bar animates, not *how* — and an animation nobody asked for is
worse than no animation.

**Exercise.** Put a failing sync provider where the composition root currently assembles its
services — when IOS10 lands, that is `NoopSync` replaced by a fake that throws on the first push —
and confirm the collection still reaches `ready`, opens offline, and only the sync surface reports
the failure. The shell should never depend on a network call to become usable.
