import CoreGraphics
import Foundation
import ImageIO

/// The seam for feature code that needs cover bytes (share, later export), so a
/// test can supply bytes without a `URLSession`.
public protocol ImageLoading: Sendable {
    func data(for url: URL) async throws -> Data
}

/// Cover bytes with the platform HTTP cache in front and an ImageIO downsampler
/// behind. Async bytes, no decoded image retained in memory (docs/ios-plan.md
/// §6): the SwiftUI layer turns the `CGImage` into its own view.
public struct ImageLoader: Sendable {
    public static let defaultMaxPixelSize = 1200

    private let http: HTTPClient

    public init(http: HTTPClient = HTTPClient(session: ImageLoader.makeSession())) {
        self.http = http
    }

    /// A session with the shared HTTP cache and the same 10 s timeout as
    /// everything else. Covers are immutable, so a cached response is always good;
    /// using `URLCache.shared` means a cover `AsyncImage` already fetched is reused
    /// by the share prefetch instead of being downloaded twice (docs/ios-plan.md §6).
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = HTTPClient.defaultTimeout
        configuration.timeoutIntervalForResource = HTTPClient.defaultTimeout
        configuration.urlCache = URLCache.shared
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }

    public func data(for url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .returnCacheDataElseLoad
        let (data, response) = try await http.send(request)
        try response.expectSuccess()
        return data
    }

    /// Downsample while decoding, so a 4000 px cover never becomes a full-size
    /// bitmap in a grid cell.
    public static func downsample(_ data: Data, maxPixelSize: Int) -> CGImage? {
        guard
            maxPixelSize > 0,
            let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

extension ImageLoader: ImageLoading {}
