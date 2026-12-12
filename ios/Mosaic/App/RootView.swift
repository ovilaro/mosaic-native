import SwiftUI

/// The IOS4 shell (docs/ios-plan.md §9.3): a UIKit tab bar over SwiftUI screens.
/// The theme is read here so a change in Settings re-applies the trait to the
/// whole container, the bar included.
struct RootView: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        TabShell(app: app, colorScheme: app.settings.theme.colorScheme)
            .ignoresSafeArea()
    }
}
