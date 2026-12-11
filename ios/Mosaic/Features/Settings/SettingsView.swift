import MosaicCore
import SwiftUI

/// Settings (IOS8a): appearance, About and Data. The sync section arrives with
/// IOS10; the danger zone with IOS8b (docs/ios-plan.md §9.7).
struct SettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var model: SettingsDataViewModel
    @State private var document: CollectionExportDocument?
    @State private var showingExporter = false
    @State private var showingImporter = false
    @State private var showingImportConfirmation = false
    @State private var exportCounts: (count: Int, deleted: Int)?
    @State private var notice: Notice?

    @MainActor
    init(transfer: any CollectionTransferring) {
        _model = State(initialValue: SettingsDataViewModel(transfer: transfer))
    }

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            Form {
                Section(Strings.appearance) {
                    Picker(Strings.theme, selection: $settings.theme) {
                        ForEach(ThemePreference.allCases, id: \.self) { preference in
                            Text(Strings.themeName(preference)).tag(preference)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("settings.theme")
                }

                Section(Strings.about) {
                    NavigationLink {
                        AboutView()
                    } label: {
                        LabeledContent(Strings.aboutMosaic, value: AppInfo.version)
                    }
                    .accessibilityIdentifier("settings.about")
                }

                Section {
                    Button {
                        Task { await beginExport() }
                    } label: {
                        Label(Strings.exportCollection, systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("settings.export")

                    Button {
                        showingImporter = true
                    } label: {
                        Label(Strings.importCollection, systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("settings.import")
                } header: {
                    Text(Strings.data)
                } footer: {
                    Text(Strings.dataFooter)
                }
            }
            .disabled(model.isBusy)
            .navigationTitle(Strings.settings)
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: document,
            contentType: .json,
            defaultFilename: "Mosaic Collection"
        ) { result in
            exportCompleted(result)
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.json]
        ) { result in
            importSelected(result)
        }
        .confirmationDialog(
            Strings.importTitle,
            isPresented: $showingImportConfirmation,
            titleVisibility: .visible,
            presenting: model.pendingSummary
        ) { _ in
            Button(Strings.replace, role: .destructive) {
                Task { await confirmImport() }
            }
            Button(Strings.cancel, role: .cancel) {
                model.cancelImport()
            }
        } message: { summary in
            if let file = model.pendingImport {
                Text(
                    Strings.importMessage(
                        summary,
                        itemCount: file.items.count,
                        deletedCount: file.deletedCount
                    )
                )
            }
        }
        .alert(
            notice?.title ?? "",
            isPresented: Binding(
                get: { notice != nil },
                set: { if !$0 { notice = nil } }
            )
        ) {
            Button(Strings.ok, role: .cancel) { notice = nil }
        } message: {
            Text(notice?.message ?? "")
        }
    }

    // MARK: Export

    private func beginExport() async {
        switch await model.prepareExport() {
        case .success(let prepared):
            exportCounts = (prepared.itemCount, prepared.deletedCount)
            document = CollectionExportDocument(data: prepared.data)
            showingExporter = true
        case .failure(let failure):
            notice = notice(for: failure)
        }
    }

    private func exportCompleted(_ result: Result<URL, any Error>) {
        defer {
            exportCounts = nil
            document = nil
        }

        switch result {
        case .success:
            guard let exportCounts else { return }
            notice = Notice(
                title: Strings.exportCompleteTitle,
                message: Strings.exportCompleteMessage(
                    exportCounts.count,
                    exportCounts.deleted
                )
            )
        case .failure(let error):
            guard !isCancellation(error) else { return }
            notice = Notice(
                title: Strings.exportFailedTitle,
                message: Strings.exportFailedMessage
            )
        }
    }

    // MARK: Import

    private func importSelected(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            Task { await beginImport(url: url) }
        case .failure(let error):
            guard !isCancellation(error) else { return }
            notice = notice(for: .invalidFile)
        }
    }

    private func beginImport(url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }

        let data: Data
        do {
            data = try await readSelectedFile(at: url)
        } catch {
            notice = Notice(
                title: Strings.importFailedTitle,
                message: Strings.importReadFailedMessage
            )
            return
        }

        switch await model.prepareImport(data: data) {
        case .success:
            showingImportConfirmation = true
        case .failure(let failure):
            notice = notice(for: failure)
        }
    }

    private func confirmImport() async {
        switch await model.confirmImport() {
        case .success(let summary):
            notice = Notice(
                title: Strings.importCompleteTitle,
                message: Strings.importCompleteMessage(summary)
            )
        case .failure(let failure):
            notice = notice(for: failure)
        }
    }

    // MARK: Copy

    private func isCancellation(_ error: any Error) -> Bool {
        (error as? CocoaError)?.code == .userCancelled
    }

    private func notice(for failure: SettingsDataViewModel.Failure) -> Notice {
        switch failure {
        case .export:
            Notice(title: Strings.exportFailedTitle, message: Strings.exportFailedMessage)
        case .emptyExport:
            Notice(title: Strings.exportEmptyTitle, message: Strings.exportEmptyMessage)
        case .invalidFile:
            Notice(title: Strings.importFailedTitle, message: Strings.importInvalidFileMessage)
        case .emptyFile:
            Notice(title: Strings.importEmptyTitle, message: Strings.importEmptyMessage)
        case .futureVersion:
            Notice(
                title: Strings.importFailedTitle,
                message: Strings.importFutureVersionMessage
            )
        case .store:
            Notice(title: Strings.importFailedTitle, message: Strings.importStoreFailedMessage)
        }
    }

    private struct Notice: Identifiable {
        let id = UUID()
        var title: String
        var message: String
    }
}

/// Reads a user-selected file off the main actor: a large backup must not block
/// the UI while the document sheet dismisses.
private func readSelectedFile(at url: URL) async throws -> Data {
    try await Task.detached(priority: .userInitiated) {
        try Data(contentsOf: url)
    }.value
}
