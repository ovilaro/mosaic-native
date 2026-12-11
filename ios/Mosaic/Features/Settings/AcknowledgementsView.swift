import Foundation
import SwiftUI

/// One shipped third-party licence (docs/licenses.md). The text is read from the
/// app bundle so the acknowledgement screen and the file that ships can never drift.
struct Acknowledgement: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var licence: String
    var resource: String
}

enum Acknowledgements {
    static let all: [Acknowledgement] = [
        Acknowledgement(
            id: "grdb",
            title: "GRDB.swift",
            licence: "MIT",
            resource: "GRDB-LICENSE"
        ),
        Acknowledgement(
            id: "inter",
            title: "Inter",
            licence: "SIL Open Font License 1.1",
            resource: "Inter-OFL"
        ),
    ]

    /// Xcode flattens resource groups, but check the folder names too so a future
    /// project change does not silently blank the screen.
    static func text(
        for acknowledgement: Acknowledgement,
        bundle: Bundle = .main
    ) -> String {
        for subdirectory in [nil, "Acknowledgements", "Fonts"] {
            guard
                let url = bundle.url(
                    forResource: acknowledgement.resource,
                    withExtension: "txt",
                    subdirectory: subdirectory
                ),
                let text = try? String(contentsOf: url, encoding: .utf8)
            else {
                continue
            }
            return text
        }
        return Strings.acknowledgementUnavailable
    }
}

/// The licence texts exactly as shipped, one section per component.
struct AcknowledgementsView: View {
    var body: some View {
        List {
            ForEach(Acknowledgements.all) { acknowledgement in
                Section {
                    Text(Acknowledgements.text(for: acknowledgement))
                        .font(.mosaicTertiary)
                        .textSelection(.enabled)
                } header: {
                    Text(acknowledgement.title)
                } footer: {
                    Text(acknowledgement.licence)
                }
            }
        }
        .navigationTitle(Strings.acknowledgements)
        .navigationBarTitleDisplayMode(.inline)
    }
}
