import MosaicCore
import SwiftUI

/// The IOS0b shell: four tabs with their own navigation stacks, no features yet.
/// IOS4 replaces the placeholders with the real collection, search and settings.
struct RootView: View {
    var body: some View {
        TabView {
            bucket(.notStarted, symbol: "tray.full")
            bucket(.inProgress, symbol: "eye")
            bucket(.finished, symbol: "archivebox")
            SettingsPlaceholderView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(.mosaicAccent)
    }

    private func bucket(_ status: ItemStatus, symbol: String) -> some View {
        NavigationStack {
            ContentUnavailableView(
                "Nothing here yet",
                systemImage: "square.stack.3d.up",
                description: Text("Items you add in \(status.displayName.lowercased()) appear here.")
            )
            .navigationTitle(status.displayName)
        }
        .tabItem { Label(status.displayName, systemImage: symbol) }
    }
}

private struct SettingsPlaceholderView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Mosaic \(version)")
                        .font(.mosaicBody)
                    Text("Your collection works offline. Sync is optional.")
                        .font(.mosaicSecondary)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview {
    RootView()
}
