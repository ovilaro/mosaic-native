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

    /// The 12 pt radius used by covers and cards.
    static let mosaicCornerRadius: CGFloat = 12
}
