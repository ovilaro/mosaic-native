import SwiftUI

/// The privacy statement (IOS8a). It describes this offline version honestly;
/// the hosted pages and the sync terms arrive with IOS11 and IOS10.
struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(Strings.privacyIntro)
                    .font(.mosaicBody)

                section(Strings.privacyCollectionTitle, Strings.privacyCollectionBody)
                section(Strings.privacyCoversTitle, Strings.privacyCoversBody)
                section(Strings.privacySyncTitle, Strings.privacySyncBody)
                section(Strings.privacyDeletionTitle, Strings.privacyDeletionBody)

                if let url = Strings.privacyPolicyURL {
                    VStack(alignment: .leading, spacing: 6) {
                        Link(Strings.privacyOnline, destination: url)
                            .font(.mosaicBody)
                            .accessibilityIdentifier("privacy.online")
                        Text(Strings.privacyOnlineNote)
                            .font(.mosaicTertiary)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(Color.mosaicScaffold)
        .navigationTitle(Strings.privacyPolicy)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.mosaicH3)
            Text(text)
                .font(.mosaicBody)
                .foregroundStyle(.secondary)
        }
    }
}
