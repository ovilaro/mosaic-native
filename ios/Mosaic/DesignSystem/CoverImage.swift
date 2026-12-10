import SwiftUI

/// A solid cover with the bundled placeholder. Missing or failed images show the
/// placeholder; a loaded cover keeps its real aspect ratio so the masonry grid
/// staggers, while the placeholder stays 2:3 (docs/ios-plan.md §9.4).
struct CoverImage: View {
    let url: URL?
    var placeholderAspectRatio: CGFloat = 2.0 / 3.0

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
        .accessibilityLabel(url == nil ? Strings.noCover : Strings.cover)
    }

    private var placeholder: some View {
        Image("CoverPlaceholder")
            .resizable()
            .aspectRatio(placeholderAspectRatio, contentMode: .fit)
    }
}

#Preview {
    CoverImage(url: nil)
        .frame(width: 160)
        .padding()
}
