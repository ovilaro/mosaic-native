import MosaicCore
import SwiftUI

/// The IOS4 shell: four tabs, each status tab owning its `NavigationStack`.
/// IOS5 replaces the empty states with the real masonry grid; IOS8 expands
/// Settings. The theme preference is applied here so every tab follows it.
struct RootView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var selection: AppTab = .bucket(.notStarted)

    var body: some View {
        TabView(selection: $selection) {
            bucket(.notStarted, symbol: "tray.full")
            bucket(.inProgress, symbol: "eye")
            bucket(.finished, symbol: "archivebox")

            SettingsPlaceholderView()
                .tag(AppTab.settings)
                .tabItem { Label(Strings.settings, systemImage: "gearshape") }
        }
        .tint(.mosaicAccent)
        .preferredColorScheme(app.settings.theme.colorScheme)
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func bucket(_ status: ItemStatus, symbol: String) -> some View {
        NavigationStack {
            ContentUnavailableView(
                Strings.emptyTitle,
                systemImage: "square.stack.3d.up",
                description: Text(Strings.emptyDescription)
            )
            .navigationTitle(Strings.statusTitle(status))
        }
        .tag(AppTab.bucket(status))
        .tabItem {
            Label(Strings.statusTitle(status), systemImage: symbol)
        }
    }
}

private enum AppTab: Hashable {
    case bucket(ItemStatus)
    case settings
}

/// A deliberately small Settings tab: enough to prove the settings store and the
/// theme injection. IOS8 owns the About, sync, export and danger-zone sections.
private struct SettingsPlaceholderView: View {
    @Environment(SettingsStore.self) private var settings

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
                }

                Section(Strings.about) {
                    LabeledContent(Strings.version, value: version)
                    Text(Strings.syncOptional)
                        .font(.mosaicSecondary)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(Strings.settings)
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? Strings.versionUnavailable
    }
}
