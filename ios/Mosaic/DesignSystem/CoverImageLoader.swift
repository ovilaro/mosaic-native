import CoreGraphics
import Foundation
import MosaicCore
import SwiftUI

/// Decoded-cover cache for the shelf, the detail and the search rows
/// (docs/ios-plan.md §9.4): one `NSCache` keyed by URL and pixel budget, one
/// in-flight decode per key, and failures left uncached so the next visit retries.
final actor CoverImageLoader {
    /// A decoded bitmap. `CGImage` is immutable; the wrapper lets a task and the
    /// cache carry it without an image type leaking into `MosaicCore`.
    final class Decoded: @unchecked Sendable {
        let image: CGImage

        init(_ image: CGImage) {
            self.image = image
        }
    }

    /// Display budgets: the 2:3 shelf card, the 260 pt detail cover and the
    /// 60 pt search thumb.
    static let cardPixelSize = 600
    static let detailPixelSize = 1200
    static let thumbnailPixelSize = 180

    private struct Key: Hashable {
        let url: URL
        let maxPixelSize: Int
    }

    private let images: any ImageLoading
    private let cache = NSCache<NSString, Decoded>()
    private var inFlight: [Key: Task<Decoded?, Never>] = [:]

    init(
        images: any ImageLoading = ImageLoader(),
        memoryLimit: Int = 64 * 1024 * 1024
    ) {
        self.images = images
        cache.totalCostLimit = memoryLimit
        cache.countLimit = 256
    }

    func image(for url: URL, maxPixelSize: Int) async -> Decoded? {
        let key = Key(url: url, maxPixelSize: maxPixelSize)
        let cacheKey = "\(url.absoluteString)#\(maxPixelSize)" as NSString

        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        if let existing = inFlight[key] {
            // One decode serves every view showing the same cover.
            return await existing.value
        }

        let images = self.images
        let task = Task.detached(priority: .userInitiated) { () -> Decoded? in
            do {
                let data = try await images.data(for: url)
                guard
                    !Task.isCancelled,
                    let image = ImageLoader.downsample(data, maxPixelSize: maxPixelSize)
                else { return nil }
                return Decoded(image)
            } catch {
                // A 404 or a timeout is not a property of the URL: no negative cache.
                return nil
            }
        }
        inFlight[key] = task

        let decoded = await task.value

        // The actor is not re-entered between these lines, so a caller arriving
        // now still joins the decode above instead of starting a duplicate.
        if let decoded {
            cache.setObject(
                decoded,
                forKey: cacheKey,
                cost: decoded.image.bytesPerRow * decoded.image.height
            )
        }
        inFlight[key] = nil
        return decoded
    }
}

private struct CoverImageLoaderKey: EnvironmentKey {
    static let defaultValue = CoverImageLoader()
}

extension EnvironmentValues {
    /// The app injects the one loader it built; previews and tests fall back to
    /// their own instance.
    var coverImageLoader: CoverImageLoader {
        get { self[CoverImageLoaderKey.self] }
        set { self[CoverImageLoaderKey.self] = newValue }
    }
}
