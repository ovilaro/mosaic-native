import SwiftUI
import UniformTypeIdentifiers

/// The export file as SwiftUI's `fileExporter` needs it: the bytes `MosaicCore`
/// produced, with no second serialisation step.
struct CollectionExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Version and build, read once from the app bundle. A missing value renders a
/// dash instead of a crash.
enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? Strings.versionUnavailable
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? Strings.versionUnavailable
    }
}
