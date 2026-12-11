import MosaicCore
import SwiftUI

/// The IOS6 search screen (docs/ios-plan.md §9.5). Debounce, cancellation,
/// paging and the added-set are in `SearchViewModel`; this view owns layout,
/// the search field/scopes and the two destructive confirmations.
struct SearchView: View {
    @State private var viewModel: SearchViewModel
    @State private var pendingRemoval: SearchResult?
    @FocusState private var fieldFocused: Bool

    @MainActor
    init(
        status: ItemStatus,
        repository: any ItemRepository,
        service: any SearchProviding,
        settings: SettingsStore
    ) {
        _viewModel = State(
            initialValue: SearchViewModel(
                targetStatus: status,
                repository: repository,
                service: service,
                settings: settings
            )
        )
    }

    var body: some View {
        @Bindable var model = viewModel

        content
            .navigationTitle(Strings.searchTitle)
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $model.query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(Strings.searchPrompt)
            )
            .searchScopes($model.scope) {
                ForEach(SearchScope.allCases, id: \.self) { scope in
                    Text(Strings.scopeName(scope)).tag(scope)
                }
            }
            .searchSuggestions {
                // Recents are a starting point, not a typing assistant: while a
                // query is present the results own the screen. This also keeps a
                // newly recorded term from re-presenting the suggestion overlay
                // over the results the moment the field is submitted.
                if viewModel.trimmedQuery.isEmpty {
                    ForEach(viewModel.recentSearches, id: \.self) { term in
                        Text(term).searchCompletion(term)
                    }
                }
            }
            .searchFocused($fieldFocused)
            .onSubmit(of: .search) {
                viewModel.commitSearch()
                fieldFocused = false
            }
            .task { fieldFocused = true }
            .confirmationDialog(
                Strings.removeTitle,
                isPresented: Binding(
                    get: { pendingRemoval != nil },
                    set: { if !$0 { pendingRemoval = nil } }
                ),
                presenting: pendingRemoval
            ) { result in
                Button(Strings.remove, role: .destructive) {
                    pendingRemoval = nil
                    Task { await viewModel.remove(result) }
                }
                Button(Strings.cancel, role: .cancel) { pendingRemoval = nil }
            } message: { result in
                Text(Strings.removeMessage(result.display.name))
            }
            .alert(
                viewModel.actionFailure == .remove
                    ? Strings.removeFailedTitle
                    : Strings.addFailedTitle,
                isPresented: Binding(
                    get: { viewModel.actionFailure != nil },
                    set: { if !$0 { viewModel.dismissActionFailure() } }
                )
            ) {
                Button(Strings.ok, role: .cancel) { viewModel.dismissActionFailure() }
            } message: {
                Text(
                    viewModel.actionFailure == .remove
                        ? Strings.removeFailedMessage
                        : Strings.addFailedMessage
                )
            }
            .sensoryFeedback(.success, trigger: viewModel.addedRevision)
            .sensoryFeedback(.warning, trigger: viewModel.removedRevision)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if viewModel.trimmedQuery.isEmpty {
            recentSearchesView
        } else if viewModel.showsEmptyResults {
            ContentUnavailableView.search(text: viewModel.trimmedQuery)
        } else {
            resultsView
        }
    }

    private var recentSearchesView: some View {
        List {
            if viewModel.recentSearches.isEmpty {
                Section {
                    Text(Strings.searchHint)
                        .font(.mosaicBody)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(viewModel.recentSearches, id: \.self) { term in
                        Button(term) { viewModel.query = term }
                            .font(.mosaicBody)
                    }
                } header: {
                    HStack {
                        Text(Strings.recentSearches)
                        Spacer()
                        Button(Strings.clear) { viewModel.clearRecentSearches() }
                            .font(.mosaicSecondary)
                            .accessibilityIdentifier("search.clearRecents")
                    }
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("search.recents")
    }

    private var resultsView: some View {
        List {
            ForEach(ItemCategory.allCases, id: \.self) { category in
                if let error = viewModel.failure(for: category) {
                    failureRow(category: category, error: error)
                }
            }

            if viewModel.addedSetFailed {
                addedSetRow
            }

            if viewModel.isSearching && viewModel.results.isEmpty {
                HStack {
                    Spacer()
                    ProgressView(Strings.searching)
                        .font(.mosaicSecondary)
                    Spacer()
                }
                .listRowSeparator(.hidden)
            } else {
                ForEach(viewModel.results) { result in
                    SearchResultRow(
                        result: result,
                        isAdded: viewModel.isAdded(result)
                    ) {
                        toggle(result)
                    }
                }

                if viewModel.hasMore {
                    loadMoreRow
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("search.results")
    }

    // MARK: Rows

    private func failureRow(category: ItemCategory, error: APIError) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "cloud.slash")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(Strings.searchSourceFailed(Strings.categoryName(category)))
                    .font(.mosaicSecondary)
                Text(error.errorDescription ?? Strings.searchFailedGeneric)
                    .font(.mosaicTertiary)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(Strings.retry) { viewModel.retry() }
                .font(.mosaicSecondary)
                .accessibilityIdentifier("search.retry.\(category.rawValue)")
        }
        .listRowSeparator(.hidden)
    }

    private var addedSetRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(Strings.addedSetFailed)
                .font(.mosaicSecondary)
            Spacer(minLength: 8)
            Button(Strings.retry) { viewModel.retryAddedSet() }
                .font(.mosaicSecondary)
                .accessibilityIdentifier("search.retryAddedSet")
        }
        .listRowSeparator(.hidden)
    }

    private var loadMoreRow: some View {
        Button {
            viewModel.loadMore()
        } label: {
            HStack {
                Spacer()
                if viewModel.isLoadingMore {
                    ProgressView()
                } else {
                    Text(Strings.loadMore)
                        .font(.mosaicSecondary)
                        .foregroundStyle(Color.mosaicAccent)
                }
                Spacer()
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.loadMore")
        .onAppear { viewModel.loadMore() }
    }

    // MARK: Actions

    private func toggle(_ result: SearchResult) {
        if viewModel.isAdded(result) {
            pendingRemoval = result
        } else {
            Task { await viewModel.add(result) }
        }
    }
}
