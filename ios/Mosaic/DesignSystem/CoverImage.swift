import SwiftUI

/// A solid cover with the bundled placeholder. Missing or failed images show the
/// placeholder; a loaded cover keeps its real aspect ratio so the masonry grid
/// staggers, while the card placeholder stays 2:3 (docs/ios-plan.md §9.4). Decoding
/// and caching live in `CoverImageLoader`, so revisiting a shelf is instant.
struct CoverImage: View {
    enum Style {
        case card
        case detail
        case thumbnail

        var maxPixelSize: Int {
            switch self {
            case .card: CoverImageLoader.cardPixelSize
            case .detail: CoverImageLoader.detailPixelSize
            case .thumbnail: CoverImageLoader.thumbnailPixelSize
            }
        }

        var placeholder: String {
            switch self {
            case .thumbnail: "ThumbPlaceholder"
            case .card, .detail: "CoverPlaceholder"
            }
        }

        var contentMode: ContentMode {
            switch self {
            case .thumbnail: .fill
            case .card, .detail: .fit
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .thumbnail: 8
            case .card, .detail: Color.mosaicCornerRadius
            }
        }

        var placeholderAspectRatio: CGFloat? {
            switch self {
            case .thumbnail: nil
            case .card, .detail: 2.0 / 3.0
            }
        }
    }

    let url: URL?
    var style: Style = .card

    @Environment(\.coverImageLoader) private var loader
    @State private var decoded: CoverImageLoader.Decoded?

    var body: some View {
        Group {
            if let image = decoded?.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: style.contentMode)
            } else {
                placeholder
            }
        }
        .clipShape(.rect(cornerRadius: style.cornerRadius))
        .accessibilityLabel(url == nil ? Strings.noCover : Strings.cover)
        .task(id: taskID) {
            decoded = nil
            guard let url else { return }
            let image = await loader.image(for: url, maxPixelSize: style.maxPixelSize)
            guard !Task.isCancelled else { return }
            decoded = image
        }
    }

    private var taskID: String {
        "\(url?.absoluteString ?? "none")#\(style.maxPixelSize)"
    }

    @ViewBuilder
    private var placeholder: some View {
        if let ratio = style.placeholderAspectRatio {
            Image(style.placeholder)
                .resizable()
                .aspectRatio(ratio, contentMode: .fit)
        } else {
            Image(style.placeholder)
                .resizable()
                .scaledToFill()
        }
    }
}

#Preview {
    CoverImage(url: nil)
        .frame(width: 160)
        .padding()
}
