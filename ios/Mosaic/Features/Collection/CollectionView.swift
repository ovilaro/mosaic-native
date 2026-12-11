import MosaicCore
import SwiftUI

/// The IOS5 collection tab (docs/ios-plan.md §9.4): one status bucket as a masonry
/// shelf, a glass toolbar with the sort menu and the filter sheet, real empty
/// states, and `+` routed to search. Observation is scoped to this bucket only
/// (parity.md row 8).
struct CollectionView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var viewModel: CollectionViewModel
    @State private var showingFilters = false
    @State private var showingSearch = false
    @State private var retryToken = 0
    @State private var width: CGFloat = 0

    private let repository: any ItemRepository
    private let searchService: any SearchProviding
    private let details: any BookDetailFetching
    private let images: any ImageLoading
    private let gridPadding: CGFloat = 12
    private let gridSpacing: CGFloat = 10

    @MainActor
    init(
        status: ItemStatus,
        repository: any ItemRepository,
        searchService: any SearchProviding,
        details: any BookDetailFetching,
        images: any ImageLoading
    ) {
        self.repository = repository
        self.searchService = searchService
        self.details = details
        self.images = images
        _viewModel = State(
            initialValue: CollectionViewModel(status: status, repository: repository)
        )
    }

    var body: some View {
        @Bindable var settings = settings

        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.mosaicScaffold)
            .navigationTitle(Strings.statusTitle(viewModel.status))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    sortMenu(selection: $settings.order)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    filterButton
                    addButton
                }
            }
            .sheet(isPresented: $showingFilters) {
                CollectionFilterSheet()
            }
            .navigationDestination(isPresented: $showingSearch) {
                SearchView(
                    status: viewModel.status,
                    repository: repository,
                    service: searchService,
                    settings: settings
                )
            }
            .task(id: query) {
                await viewModel.observe(
                    order: query.order,
                    categories: query.categories
                )
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.content(isFiltering: isFiltering) {
        case .loading:
            ProgressView()
                .tint(.mosaicAccent)
                .accessibilityLabel(Strings.loading)
        case .failed:
            ContentUnavailableView {
                Label(Strings.collectionErrorTitle, systemImage: "exclamationmark.triangle")
            } description: {
                Text(Strings.collectionErrorMessage)
            } actions: {
                Button(Strings.retry) { retryToken += 1 }
                    .buttonStyle(.borderedProminent)
                    .tint(.mosaicAccent)
                    .accessibilityIdentifier("collection.retry")
            }
        case .empty:
            emptyState(
                title: Strings.emptyTitle,
                description: Strings.emptyDescription,
                symbol: "square.stack.3d.up",
                actionTitle: Strings.addItem,
                actionIdentifier: "collection.addFromEmpty"
            ) {
                showingSearch = true
            }
        case .filteredEmpty:
            emptyState(
                title: Strings.filteredEmptyTitle,
                description: Strings.filteredEmptyDescription,
                symbol: "line.3.horizontal.decrease.circle",
                actionTitle: Strings.clearFilters,
                actionIdentifier: "collection.clearFilters"
            ) {
                clearFilters()
            }
        case .grid(let items):
            grid(items)
        }
    }

    private func grid(_ items: [Item]) -> some View {
        ScrollView {
            MasonryLayout(
                columns: MasonryMetrics.columnCount(for: max(0, width - gridPadding * 2)),
                spacing: gridSpacing,
                itemSpacing: gridSpacing
            ) {
                ForEach(items) { item in
                    NavigationLink {
                        DetailView(
                            itemID: item.id,
                            repository: repository,
                            details: details,
                            images: images
                        )
                    } label: {
                        CollectionCard(item: item)
                    }
                    .buttonStyle(.plain)
                    // The link is the card's accessibility element; keeping one
                    // identifier makes the shelf tappable and inspectable.
                    .accessibilityIdentifier("collection.item.\(item.apiId)")
                }
            }
            .padding(.horizontal, gridPadding)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("collection.grid")
    }

    private func emptyState(
        title: String,
        description: String,
        symbol: String,
        actionTitle: String,
        actionIdentifier: String,
        action: @escaping () -> Void
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(description)
        } actions: {
            Button(actionTitle, action: action)
                .buttonStyle(.borderedProminent)
                .tint(.mosaicAccent)
                .accessibilityIdentifier(actionIdentifier)
        }
    }

    // MARK: Toolbar

    private func sortMenu(selection: Binding<ItemOrder>) -> some View {
        Menu {
            Picker(Strings.sort, selection: selection) {
                ForEach(ItemOrder.allCases, id: \.self) { order in
                    Label(Strings.orderName(order), image: order.iconName)
                        .tag(order)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(selection.wrappedValue.iconName)
        }
        .accessibilityLabel(Strings.sort)
        .accessibilityIdentifier("collection.sort")
    }

    private var filterButton: some View {
        Button {
            showingFilters = true
        } label: {
            Image(systemName: isFiltering
                ? "line.3.horizontal.decrease.circle.fill"
                : "line.3.horizontal.decrease.circle")
                .foregroundStyle(isFiltering ? Color.mosaicAccent : Color.primary)
        }
        .accessibilityLabel(Strings.filterCategories)
        .accessibilityValue(isFiltering ? Strings.filterActive : "")
        .accessibilityIdentifier("collection.filter")
    }

    private var addButton: some View {
        Button {
            showingSearch = true
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel(Strings.addItem)
        .accessibilityIdentifier("collection.add")
    }

    // MARK: State

    /// Restarting the `.task` when any of these changes is what re-scopes the
    /// observation; the view model never polls.
    private var query: CollectionQuery {
        CollectionQuery(
            order: settings.order,
            categories: settings.enabledCategories(in: .list),
            retryToken: retryToken
        )
    }

    private var isFiltering: Bool {
        settings.enabledCategories(in: .list) != Set(ItemCategory.allCases)
    }

    private func clearFilters() {
        for category in ItemCategory.allCases {
            settings.setFilter(true, for: category, in: .list)
        }
    }
}

private struct CollectionQuery: Hashable {
    var order: ItemOrder
    var categories: Set<ItemCategory>
    var retryToken: Int
}
