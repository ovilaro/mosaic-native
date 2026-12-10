import CoreTransferable
import Foundation
import ImageIO
import MosaicCore
import UniformTypeIdentifiers

/// The share attachments shared by both variants: a `.txt` summary and, when the
/// cover was prefetched, a downsampled `.jpg`. Both are real files so the share
/// sheet can offer them together (docs/ios-plan.md §9.6).
enum ShareFiles {
    /// Name, short description, summary and (for books) the Open Library page.
    /// Empty fragments are omitted, never interpolated as `nil` or `"null"`.
    static func text(for item: Item) -> String {
        let display = item.display
        var parts: [String] = [display.name]
        if let shortDesc = nonEmpty(display.shortDesc) {
            parts.append(shortDesc)
        }
        if let summary = nonEmpty(display.summary) {
            parts.append(summary)
        }
        if let url = shareURL(for: item) {
            parts.append(url.absoluteString)
        }
        return parts.joined(separator: "\n")
    }

    /// A stable, filesystem-safe base name for both attachments.
    static func fileBaseName(for item: Item) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        var cleaned = item.display.name
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: "-")
        while cleaned.contains("--") {
            cleaned = cleaned.replacingOccurrences(of: "--", with: "-")
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        let name = cleaned.isEmpty ? "Item" : String(cleaned.prefix(60))
        return "Mosaic-\(name)"
    }

    static func writeText(for item: Item) throws -> URL {
        let url = try stagingDirectory()
            .appending(path: fileBaseName(for: item) + ".txt")
        try text(for: item).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func writeImage(_ jpeg: Data, for item: Item) throws -> URL {
        let url = try stagingDirectory()
            .appending(path: fileBaseName(for: item) + ".jpg")
        try jpeg.write(to: url, options: .atomic)
        return url
    }

    static func jpegData(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data as CFMutableData,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            )
        else { return nil }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    // MARK: Helpers

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else { return nil }
        return trimmed
    }

    /// IGDB exposes no stable page URL in the stored object, so games carry no
    /// link; a book links to its Open Library work.
    private static func shareURL(for item: Item) -> URL? {
        guard item.category == .book,
              let content = try? item.payload.decodedBook(),
              let key = content.search.key,
              key.hasPrefix("/works/") || key.hasPrefix("/books/"),
              let url = URL(string: "https://openlibrary.org" + key)
        else { return nil }
        return url
    }

    private static func stagingDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "MosaicShare-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }
}

/// Text-only share (parity.md row 17). Used whenever the cover is absent or its
/// prefetch failed: a representation that cannot throw leaves the share intact
/// instead of failing the whole export.
struct ItemTextShare: Transferable, Sendable {
    let item: Item

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { share in
            SentTransferredFile(try ShareFiles.writeText(for: share.item))
        }
    }
}

/// Text plus a cover JPEG. The image bytes arrive *before* the share sheet opens
/// (`fetchImageData`), so no representation performs network I/O at export time —
/// the failure mode that would otherwise take the text share down with it.
struct ItemShare: Transferable, Sendable {
    let item: Item
    /// Already downsampled JPEG bytes.
    let imageData: Data

    static let imageTimeout: Duration = .seconds(10)
    static let imageMaxPixelSize = 1200
    static let jpegQuality = 0.9

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { share in
            SentTransferredFile(try ShareFiles.writeText(for: share.item))
        }
        FileRepresentation(exportedContentType: .jpeg) { share in
            SentTransferredFile(try ShareFiles.writeImage(share.imageData, for: share.item))
        }
    }

    /// The prefetch: cover bytes raced against a 10 s timeout, downsampled and
    /// JPEG-encoded once. Any failure — 404, timeout, undecodable bytes — is
    /// `nil`, which the detail screen turns into a text-only share.
    static func fetchImageData(
        from url: URL,
        images: any ImageLoading,
        timeout: Duration = ItemShare.imageTimeout
    ) async -> Data? {
        do {
            let data = try await race(
                { try await images.data(for: url) },
                timeout: timeout
            )
            guard
                let image = ImageLoader.downsample(
                    data,
                    maxPixelSize: ItemShare.imageMaxPixelSize
                ),
                let jpeg = ShareFiles.jpegData(image, quality: ItemShare.jpegQuality)
            else { return nil }
            return jpeg
        } catch {
            return nil
        }
    }

    /// Whichever finishes first wins; the loser is cancelled.
    private static func race(
        _ work: @escaping @Sendable () async throws -> Data,
        timeout: Duration
    ) async throws -> Data {
        try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw CancellationError()
            }
            guard let data = try await group.next() else {
                throw CancellationError()
            }
            group.cancelAll()
            return data
        }
    }

    // MARK: Test-facing forwards

    static func text(for item: Item) -> String { ShareFiles.text(for: item) }
    static func fileBaseName(for item: Item) -> String { ShareFiles.fileBaseName(for: item) }
    func writeText() throws -> URL { try ShareFiles.writeText(for: item) }
    func writeImage() throws -> URL { try ShareFiles.writeImage(imageData, for: item) }
}
