import MosaicCore
import SwiftUI
import UIKit

/// One status tab: its `UINavigationController`, the hosted shelf, and the two
/// pushes it owns (detail and search). The coordinator survives as long as the
/// tab bar controller keeps the navigation controller it was built around.
@MainActor
final class CollectionCoordinator {
    let navigation: UINavigationController

    private let app: AppEnvironment
    private let status: ItemStatus

    init(status: ItemStatus, app: AppEnvironment) {
        self.status = status
        self.app = app

        let navigation = UINavigationController()
        navigation.navigationBar.prefersLargeTitles = true
        self.navigation = navigation

        let shelf = CollectionView(
            status: status,
            repository: app.repository,
            onOpenItem: { [weak self] item in self?.open(item) },
            onSearch: { [weak self] in self?.openSearch() }
        )
        navigation.setViewControllers([app.hosting(shelf)], animated: false)
    }

    func open(_ item: Item) {
        let detail = DetailView(
            itemID: item.id,
            repository: app.repository,
            details: app.details,
            images: app.images,
            onClose: { [weak self] in
                self?.navigation.popViewController(animated: true)
            }
        )
        let host = app.hosting(detail)
        // Read by the navigation controller when it builds the transition, so the
        // bar leaves and returns with the interactive back gesture.
        host.hidesBottomBarWhenPushed = true
        navigation.pushViewController(host, animated: true)
    }

    func openSearch() {
        let search = SearchView(
            status: status,
            repository: app.repository,
            service: app.search,
            settings: app.settings
        )
        navigation.pushViewController(app.hosting(search), animated: true)
    }
}
