import SwiftUI

/// A solid cover with the bundled placeholder. Missing or failed images show the
/// placeholder; nothing here uses glass or a Material look-alike.
struct CoverImage: View {
    let url: URL?
    var aspectRatio: CGFloat = 2.0 / 3.0

    var body: some View {
        Color(.secondarySystemFill)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                if let url {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
            .accessibilityLabel(url == nil ? "No cover" : "Cover")
    }

    private var placeholder: some View {
        Image("CoverPlaceholder")
            .resizable()
            .scaledToFill()
    }
}

#Preview {
    CoverImage(url: nil)
        .frame(width: 160)
        .padding()
}
