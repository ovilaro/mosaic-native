import MosaicCore
import SwiftUI

/// The settings enum mapped to SwiftUI. `nil` follows the system appearance;
/// the other two force a scheme for every tab (docs/ios-plan.md §9.1).
extension ThemePreference {
    var colorScheme: ColorScheme? {
        switch self {
        case .white: .light
        case .black: .dark
        case .device: nil
        }
    }
}

/// Content palette ported from the Flutter app (docs/ios-plan.md §9.2). Each
/// name is an asset-catalog colour with a light/dark pair; chrome colours are
/// the system's job and are intentionally absent.
extension Color {
    /// #3B82F6, the collection accent.
    static let mosaicAccent = Color("AccentColor")
    static let veryDarkGrey = Color("VeryDarkGrey")
    static let darkGrey = Color("DarkGrey")
    static let mediumGrey = Color("MediumGrey")
    static let lightGrey = Color("LightGrey")
    static let veryLightGrey = Color("VeryLightGrey")
    static let darkWhite = Color("DarkWhite")
    static let mosaicScaffold = Color("Scaffold")

    /// The card surface: `#F2F2F7` / `#1C1C1E`. A real surface token, so the text
    /// greys are never reused as a background (docs/ios-plan.md §9.2).
    static let mosaicCard = Color("Card")

    /// The 12 pt radius used by covers and cards.
    static let mosaicCornerRadius: CGFloat = 12

    /// The name overlay scrim from the Flutter card: `#21252999`, a solid colour,
    /// never glass (docs/ios-plan.md §9.4).
    static let mosaicCoverScrim = Color(
        red: 33.0 / 255.0,
        green: 37.0 / 255.0,
        blue: 41.0 / 255.0
    ).opacity(0.6)

    /// `#DDDDDD`, kept above 3:1 against the scrim (docs/ios-plan.md §9.1).
    static let mosaicCoverText = Color(
        red: 221.0 / 255.0,
        green: 221.0 / 255.0,
        blue: 221.0 / 255.0
    )
}
