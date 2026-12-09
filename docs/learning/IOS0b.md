# IOS0b — iOS scaffold, tooling, design system

**Concepts covered.** XcodeGen keeps `project.yml` as the only project source, so parallel agents
never merge a `project.pbxproj`; a local Swift package (`MosaicCore`) keeps everything that is not
SwiftUI testable on macOS; asset catalogs carry light/dark palette pairs, SVG vector images and
the app icon; `UIAppFonts` bundles Inter so text renders offline; the pre-build script turns
`.env` into a gitignored `Secrets.swift` and fails the build instead of crashing at runtime;
`PrivacyInfo.xcprivacy` declares the one accessed API (UserDefaults) and no tracking; and
`MasonryLayout` separates pure column geometry (`MasonryMetrics`) from the SwiftUI `Layout` so the
height maths is unit-testable without snapshots.

**Exercise.** Change `MasonryMetrics.columnCount`'s 300 pt threshold to 200 and predict the
columns on a 390 pt iPhone and a 900 pt landscape; then add a test with four items of heights
`[120, 60, 90, 30]` and check which column each lands in. Finally, measure `sizeThatFits` for the
same items in a throwaway `Layout` spike and compare it with the metric's result — they must
match, or the wrapper is proposing the wrong width.
