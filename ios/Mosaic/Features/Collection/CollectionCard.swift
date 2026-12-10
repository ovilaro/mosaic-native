import MosaicCore
import SwiftUI

/// One cover card in the shelf (docs/ios-plan.md §9.4): a solid, opaque cover with
/// its real aspect ratio, the category ribbon top-right and the name on a solid
/// scrim. Never glass — the content stays readable over any cover.
struct CollectionCard: View {
    let item: Item

    var body: some View {
        ZStack(alignment: .topTrailing) {
            CoverImage(url: item.display.coverURL)
            CategoryRibbon(category: item.category)
        }
        .overlay(alignment: .bottom) {
            Text(item.display.name)
                .font(.mosaicTertiary)
                .foregroundStyle(Color.mosaicCoverText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .background(Color.mosaicCoverScrim)
        }
        .background(Color.veryLightGrey)
        .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityIdentifier("collection.item.\(item.apiId)")
    }

    /// Name, category and the short description; the cover itself is decorative,
    /// so VoiceOver reads one meaningful element per card (parity.md row 24).
    private var accessibilityDescription: String {
        [item.display.name, Strings.categoryName(item.category), item.display.shortDesc]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: ", ")
    }
}

#Preview {
    let payload = ItemPayload(
        raw: .object([
            "schemaVersion": .number(1),
            "category": .string("game"),
            "apiId": .string("preview"),
            "game": .object(["name": .string("Celeste")]),
            "book": .null,
            "display": .object([
                "name": .string("Celeste"),
                "shortDesc": .string(" Main Game (2018)"),
                "thumbURL": .null,
                "coverURL": .null,
                "summary": .null,
                "storyInfo": .array([]),
                "itemInfo": .array([]),
            ]),
        ])
    )
    Group {
        if let item = try? Item.make(payload: payload) {
            CollectionCard(item: item)
                .frame(width: 170)
                .padding()
        }
    }
}
