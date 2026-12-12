import MosaicCore
import SwiftUI
import UIKit

/// The IOS4 shell (docs/ios-plan.md §9.3): a UIKit `UITabBarController` with one
/// `UINavigationController` per status tab. Screens stay SwiftUI; the container
/// owns the push, so the detail hides the bar through `hidesBottomBarWhenPushed`
/// — read by the navigation controller as part of the transition — instead of a
/// SwiftUI preference applied after it.
struct TabShell: UIViewControllerRepresentable {
    let app: AppEnvironment
    let colorScheme: ColorScheme?

    func makeUIViewController(context: Context) -> ShellTabBarController {
        ShellTabBarController(app: app, colorScheme: colorScheme)
    }

    func updateUIViewController(
        _ controller: ShellTabBarController,
        context: Context
    ) {
        controller.applyTheme(colorScheme)
    }
}

/// Owns the four tabs and keeps the coordinators alive: the shelf's tap closures
/// capture their coordinator weakly, so a deallocated coordinator would swallow
/// every push.
final class ShellTabBarController: UITabBarController {
    private(set) var collections: [CollectionCoordinator] = []

    init(app: AppEnvironment, colorScheme: ColorScheme?) {
        super.init(nibName: nil, bundle: nil)

        tabBar.tintColor = UIColor(Color.mosaicAccent)
        tabBarMinimizeBehavior = .onScrollDown

        collections = ShellTabBarController.statusTabs.enumerated().map { index, tab in
            let coordinator = CollectionCoordinator(status: tab.status, app: app)
            coordinator.navigation.tabBarItem = UITabBarItem(
                title: Strings.statusTitle(tab.status),
                image: UIImage(systemName: tab.symbol),
                tag: index
            )
            return coordinator
        }

        let settings = app.hosting(SettingsView(transfer: app.repository))
        settings.tabBarItem = UITabBarItem(
            title: Strings.settings,
            image: UIImage(systemName: "gearshape"),
            tag: collections.count
        )

        viewControllers = collections.map(\.navigation) + [settings]
        applyTheme(colorScheme)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// The app's theme override reaches the bar and every hosted screen through
    /// the trait collection; SwiftUI reads it from there.
    func applyTheme(_ colorScheme: ColorScheme?) {
        switch colorScheme {
        case .some(.light):
            overrideUserInterfaceStyle = .light
        case .some(.dark):
            overrideUserInterfaceStyle = .dark
        case .none:
            overrideUserInterfaceStyle = .unspecified
        @unknown default:
            overrideUserInterfaceStyle = .unspecified
        }
    }

    private static let statusTabs: [(status: ItemStatus, symbol: String)] = [
        (.notStarted, "tray.full"),
        (.inProgress, "eye"),
        (.finished, "archivebox"),
    ]
}

@MainActor
extension AppEnvironment {
    /// One injection point for every hosted screen: the composition root, the
    /// settings store, the shared cover cache and the default tint.
    func hosting<Content: View>(_ content: Content) -> UIHostingController<AnyView> {
        UIHostingController(
            rootView: AnyView(
                content
                    .environment(self)
                    .environment(settings)
                    .environment(\.coverImageLoader, covers)
                    .tint(.mosaicAccent)
            )
        )
    }
}
