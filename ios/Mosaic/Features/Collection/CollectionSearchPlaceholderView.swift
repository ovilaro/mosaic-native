import MosaicCore
import SwiftUI

/// IOS5 routes `+` from every shelf to a destination that already carries the
/// target status. IOS6 replaces this stand-in with the real search screen; keeping
/// the route here means the collection feature is complete without pre-empting it.
struct CollectionSearchPlaceholderView: View {
    let status: ItemStatus

    var body: some View {
        ContentUnavailableView {
            Label(Strings.searchTitle, systemImage: "magnifyingglass")
        } description: {
            Text(Strings.searchPlaceholder(Strings.statusTitle(status)))
        }
        .navigationTitle(Strings.searchTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        CollectionSearchPlaceholderView(status: .notStarted)
    }
}
