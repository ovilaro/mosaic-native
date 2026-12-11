import os
import SwiftUI

private let bootstrapLogger = Logger(
    subsystem: "app.mosaic-native.ios",
    category: "bootstrap"
)

@main
struct MosaicApp: App {
    private enum Phase {
        case loading
        case ready(AppEnvironment)
        case failed(String)
    }

    @State private var phase: Phase = .loading

    var body: some Scene {
        WindowGroup {
            Group {
                switch phase {
                case .loading:
                    LoadingView()
                case .ready(let environment):
                    RootView()
                        .environment(environment)
                        .environment(environment.settings)
                        .environment(\.coverImageLoader, environment.covers)
                case .failed(let message):
                    BootstrapFailureView(message: message, retry: retry)
                }
            }
            .task { await bootstrap() }
        }
    }

    @MainActor
    private func bootstrap() async {
        guard case .loading = phase else { return }

        do {
            let environment = try AppEnvironment.live()
            #if DEBUG
            await environment.prepareForUITests()
            #endif
            phase = .ready(environment)
        } catch {
            // Domain and code only: the message can name the user's filesystem.
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            bootstrapLogger.error(
                "Bootstrap failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
            phase = .failed(Strings.bootstrapMessage)
        }
    }

    @MainActor
    private func retry() {
        phase = .loading
        Task { await bootstrap() }
    }
}

private struct LoadingView: View {
    var body: some View {
        ZStack {
            Color.mosaicScaffold.ignoresSafeArea()
            ProgressView(Strings.loading)
                .font(.mosaicBody)
                .tint(.mosaicAccent)
        }
    }
}

private struct BootstrapFailureView: View {
    var message: String
    var retry: @MainActor () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(Strings.bootstrapTitle, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
                .font(.mosaicBody)
        } actions: {
            Button(Strings.retry, action: retry)
                .buttonStyle(.borderedProminent)
                .tint(.mosaicAccent)
        }
    }
}
