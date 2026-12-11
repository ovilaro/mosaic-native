import SwiftUI

/// About (IOS8a): version, the required IGDB attribution, Open Library, the
/// licence, the shipped acknowledgements and the privacy statement.
struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(Strings.appName)
                        .font(.mosaicH1)
                    Text(Strings.aboutBlurb)
                        .font(.mosaicSecondary)
                        .foregroundStyle(.secondary)
                    Text(Strings.madeByAuthor)
                        .font(.mosaicTertiary)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("about.author")
                }
                .padding(.vertical, 4)

                LabeledContent(Strings.version, value: AppInfo.version)
                LabeledContent(Strings.build, value: AppInfo.build)
            }

            Section {
                if let url = Strings.igdbURL {
                    Link(Strings.poweredByIGDB, destination: url)
                        .accessibilityIdentifier("about.igdb")
                }
                if let url = Strings.openLibraryURL {
                    Link(Strings.openLibraryAttribution, destination: url)
                        .accessibilityIdentifier("about.openLibrary")
                }
            }

            Section {
                if let url = Strings.agplURL {
                    Link(Strings.agpl, destination: url)
                        .accessibilityIdentifier("about.license")
                }
                if let url = Strings.repositoryURL {
                    Link(Strings.sourceCode, destination: url)
                        .accessibilityIdentifier("about.source")
                }
                NavigationLink(Strings.acknowledgements) {
                    AcknowledgementsView()
                }
                .accessibilityIdentifier("about.acknowledgements")
                NavigationLink(Strings.privacyPolicy) {
                    PrivacyView()
                }
                .accessibilityIdentifier("about.privacy")
            } footer: {
                Text(Strings.copyright)
            }
        }
        .navigationTitle(Strings.aboutMosaic)
        .navigationBarTitleDisplayMode(.inline)
    }
}
