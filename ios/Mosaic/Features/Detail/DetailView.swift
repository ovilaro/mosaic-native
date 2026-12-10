import MosaicCore
import SwiftUI

/// The IOS7 detail screen (docs/ios-plan.md §9.6). Loading happens in `.task`,
/// never in `body` (parity.md row 13); the pending/failed/complete states and every
/// action live in `DetailViewModel`. The navigation title carries the name, so the
/// content does not repeat it (§9.8).
struct DetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: DetailViewModel
    @State private var showingDeleteConfirmation = false
    @State private var showingRefreshInfo = false

    @MainActor
    init(
        itemID: UUID,
        repository: any ItemRepository,
        details: any BookDetailFetching,
        images: any ImageLoading
    ) {
        _model = State(
            initialValue: DetailViewModel(
                id: itemID,
                repository: repository,
                details: details,
                images: images
            )
        )
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.mosaicScaffold)
            .navigationTitle(model.item?.display.name ?? Strings.itemDetailTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { shareButton }
            .task { await model.load() }
            .confirmationDialog(
                Strings.deleteTitle,
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible,
                presenting: model.item
            ) { _ in
                Button(Strings.delete, role: .destructive) {
                    Task { await model.delete() }
                }
                Button(Strings.cancel, role: .cancel) {}
            } message: { item in
                Text(Strings.deleteMessage(item.display.name))
            }
            .alert(
                actionFailureTitle,
                isPresented: Binding(
                    get: { model.actionFailure != nil },
                    set: { if !$0 { model.dismissActionFailure() } }
                )
            ) {
                Button(Strings.ok, role: .cancel) { model.dismissActionFailure() }
            } message: {
                Text(actionFailureMessage)
            }
            .onChange(of: model.didDelete) { _, deleted in
                if deleted { dismiss() }
            }
            .sensoryFeedback(.selection, trigger: model.statusRevision)
            .sensoryFeedback(.warning, trigger: model.didDelete)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let item = model.item {
            detail(item)
        } else {
            switch model.phase {
            case .missing:
                ContentUnavailableView {
                    Label(Strings.itemMissingTitle, systemImage: "questionmark.folder")
                } description: {
                    Text(Strings.itemMissingMessage)
                }
            case .failed:
                ContentUnavailableView {
                    Label(
                        Strings.detailReadFailedTitle,
                        systemImage: "exclamationmark.triangle"
                    )
                } description: {
                    Text(Strings.detailReadFailedMessage)
                } actions: {
                    Button(Strings.retry) {
                        Task { await model.load() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.mosaicAccent)
                    .accessibilityIdentifier("detail.reload")
                }
            default:
                ProgressView()
                    .tint(.mosaicAccent)
                    .accessibilityLabel(Strings.loading)
                    .accessibilityIdentifier("detail.loading")
            }
        }
    }

    private func detail(_ item: Item) -> some View {
        ScrollView {
            VStack(alignment: .center, spacing: 16) {
                cover(item)

                if !item.display.shortDesc
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
                {
                    Text(item.display.shortDesc)
                        .font(.mosaicH3)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                statusPicker(item)
                refreshDateRow
                detailState

                if let summary = item.display.summary,
                   !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    Text(summary)
                        .font(.mosaicBody)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }

                storySections(item)
                infoSections(item)
                deleteButton
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .accessibilityIdentifier("detail.content")
    }

    private func cover(_ item: Item) -> some View {
        ZStack(alignment: .topTrailing) {
            CoverImage(url: item.display.coverURL)
            CategoryRibbon(category: item.category)
        }
        .background(Color.veryLightGrey)
        .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
        .frame(maxWidth: 260)
    }

    private func statusPicker(_ item: Item) -> some View {
        Picker(
            Strings.status,
            selection: Binding(
                get: { item.status },
                set: { status in
                    Task { await model.setStatus(status) }
                }
            )
        ) {
            ForEach(ItemStatus.allCases, id: \.self) { status in
                Text(Strings.statusTitle(status)).tag(status)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel(Strings.status)
        .accessibilityIdentifier("detail.status")
    }

    private var refreshDateRow: some View {
        HStack(spacing: 8) {
            Button(Strings.refreshDate) {
                Task { await model.refreshDate() }
            }
            .buttonStyle(.bordered)
            .tint(.mosaicAccent)
            .font(.mosaicSecondary)
            .accessibilityIdentifier("detail.refreshDate")

            Button {
                showingRefreshInfo = true
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Strings.refreshDateInfoLabel)
            .accessibilityIdentifier("detail.refreshInfo")
            .popover(isPresented: $showingRefreshInfo) {
                Text(Strings.refreshDateInfo)
                    .font(.mosaicSecondary)
                    .padding()
                    .frame(maxWidth: 300)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    @ViewBuilder
    private var detailState: some View {
        switch model.phase {
        case .pending:
            HStack(spacing: 10) {
                ProgressView()
                Text(Strings.loadingDetails)
                    .font(.mosaicSecondary)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color.darkWhite)
            .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
            .accessibilityIdentifier("detail.pending")
        case .failed:
            VStack(spacing: 10) {
                Text(detailFailureMessage)
                    .font(.mosaicSecondary)
                    .multilineTextAlignment(.center)
                Button(Strings.retry) {
                    Task { await model.retry() }
                }
                .buttonStyle(.borderedProminent)
                .tint(.mosaicAccent)
                .accessibilityIdentifier("detail.retry")
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color.darkWhite)
            .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
            .accessibilityIdentifier("detail.failed")
        case .loading, .complete, .missing:
            EmptyView()
        }
    }

    @ViewBuilder
    private func storySections(_ item: Item) -> some View {
        if !item.display.storyInfo.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(item.display.storyInfo.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(row.label)
                            .font(.mosaicH3)
                        Text(row.value)
                            .font(.mosaicBody)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .background(Color.darkWhite)
            .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
            .accessibilityIdentifier("detail.storyInfo")
        }
    }

    @ViewBuilder
    private func infoSections(_ item: Item) -> some View {
        if !item.display.itemInfo.isEmpty {
            ItemInfoTable(rows: item.display.itemInfo)
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showingDeleteConfirmation = true
        } label: {
            Text(Strings.deleteItem)
                .font(.mosaicSecondary)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .accessibilityIdentifier("detail.delete")
        .padding(.top, 8)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var shareButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let item = model.item {
                if let image = model.shareImage {
                    ShareLink(
                        item: ItemShare(item: item, imageData: image),
                        preview: SharePreview(item.display.name)
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel(Strings.share)
                    .accessibilityIdentifier("detail.share")
                } else {
                    ShareLink(
                        item: ItemTextShare(item: item),
                        preview: SharePreview(item.display.name)
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel(Strings.share)
                    .accessibilityIdentifier("detail.share")
                }
            }
        }
    }

    // MARK: Copy

    private var detailFailureMessage: String {
        if case let .details(error) = model.failure,
           let description = error?.errorDescription
        {
            return description
        }
        return Strings.detailLoadFailed
    }

    private var actionFailureTitle: String {
        switch model.actionFailure {
        case .status: Strings.statusFailedTitle
        case .refresh: Strings.refreshFailedTitle
        case .delete: Strings.deleteFailedTitle
        case nil: ""
        }
    }

    private var actionFailureMessage: String {
        switch model.actionFailure {
        case .status: Strings.statusFailedMessage
        case .refresh: Strings.refreshFailedMessage
        case .delete: Strings.deleteFailedMessage
        case nil: ""
        }
    }
}

#Preview {
    NavigationStack {
        DetailView(
            itemID: UUID(),
            repository: PreviewRepository(),
            details: PreviewDetailService(),
            images: ImageLoader()
        )
    }
}

private struct PreviewRepository: ItemRepository {
    func item(id: UUID) async throws -> Item? {
        var payload = ItemPayload(
            raw: .object([
                "schemaVersion": .number(1),
                "category": .string("game"),
                "apiId": .string("preview"),
                "game": .object([
                    "name": .string("Celeste"),
                    "summary": .string("A tough as nails platformer."),
                ]),
                "book": .null,
            ])
        )
        try payload.setDisplay(try DisplayDerivation.payload(payload))
        return try Item.make(payload: payload)
    }

    func items(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) async throws -> [Item] { [] }
    func allItems(order: ItemOrder) async throws -> [Item] { [] }
    func addedApiIds() async throws -> Set<ApiRef> { [] }
    func pendingConflictCount() async throws -> Int { 0 }
    func add(
        _ payload: ItemPayload,
        status: ItemStatus,
        now: Date
    ) async throws -> Item { throw PreviewError.unimplemented }
    func setStatus(id: UUID, to status: ItemStatus, now: Date) async throws {}
    func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState,
        now: Date
    ) async throws {}
    func setDetailState(id: UUID, state: DetailState, now: Date) async throws {}
    func touch(id: UUID, now: Date) async throws {}
    func delete(id: UUID, now: Date) async throws {}
    func deleteAll(now: Date) async throws -> Int { 0 }
    func observe(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

private enum PreviewError: Error {
    case unimplemented
}

private struct PreviewDetailService: BookDetailFetching {
    func fetchDetails(
        workOLID: String?,
        editionOLID: String?
    ) async throws -> BookDetail {
        BookDetail()
    }
}
