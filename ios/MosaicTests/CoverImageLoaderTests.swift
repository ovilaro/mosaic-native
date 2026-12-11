import MosaicCore
import UIKit
import XCTest

@testable import Mosaic

/// The decoded-cover cache (docs/ios-plan.md §9.4): one fetch per URL and budget,
/// one decode shared by every view asking at the same time, failures retried.
@MainActor
final class CoverImageLoaderTests: XCTestCase {
    func testASecondLoadOfTheSameURLAndBudgetHitsTheCache() async throws {
        let jpeg = try makeJPEG(size: 800)
        let images = CountingImageLoader(data: jpeg)
        let loader = CoverImageLoader(images: images)
        let url = try XCTUnwrap(URL(string: "https://covers.example.com/card.jpg"))

        let first = await loader.image(for: url, maxPixelSize: CoverImageLoader.cardPixelSize)
        let second = await loader.image(for: url, maxPixelSize: CoverImageLoader.cardPixelSize)

        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        let calls = await images.calls
        XCTAssertEqual(calls, 1)
    }

    func testThePixelBudgetIsHonoured() async throws {
        let jpeg = try makeJPEG(size: 1200)
        let loader = CoverImageLoader(images: CountingImageLoader(data: jpeg))
        let url = try XCTUnwrap(URL(string: "https://covers.example.com/thumb.jpg"))

        let loaded = await loader.image(
            for: url,
            maxPixelSize: CoverImageLoader.thumbnailPixelSize
        )
        let decoded = try XCTUnwrap(loaded)

        XCTAssertLessThanOrEqual(
            max(decoded.image.width, decoded.image.height),
            CoverImageLoader.thumbnailPixelSize
        )
    }

    func testConcurrentLoadsShareOneDecode() async throws {
        let jpeg = try makeJPEG(size: 800)
        let images = CountingImageLoader(data: jpeg, delay: .milliseconds(80))
        let loader = CoverImageLoader(images: images)
        let url = try XCTUnwrap(URL(string: "https://covers.example.com/shared.jpg"))

        async let first = loader.image(for: url, maxPixelSize: CoverImageLoader.cardPixelSize)
        async let second = loader.image(for: url, maxPixelSize: CoverImageLoader.cardPixelSize)
        let pair = await (first, second)

        XCTAssertNotNil(pair.0)
        XCTAssertNotNil(pair.1)
        let calls = await images.calls
        XCTAssertEqual(calls, 1, "Both views must wait on the same decode")
    }

    func testAFailureIsNotCached() async throws {
        let jpeg = try makeJPEG(size: 800)
        let images = CountingImageLoader(data: jpeg, failing: true)
        let loader = CoverImageLoader(images: images)
        let url = try XCTUnwrap(URL(string: "https://covers.example.com/retry.jpg"))

        let failed = await loader.image(for: url, maxPixelSize: CoverImageLoader.cardPixelSize)
        XCTAssertNil(failed)

        await images.setFailing(false)
        let recovered = await loader.image(for: url, maxPixelSize: CoverImageLoader.cardPixelSize)

        XCTAssertNotNil(recovered)
        let calls = await images.calls
        XCTAssertEqual(calls, 2)
    }

    // MARK: Helpers

    private func makeJPEG(size: CGFloat) throws -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: size, height: size),
            format: format
        )
        let image = renderer.image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
    }
}

private actor CountingImageLoader: ImageLoading {
    private(set) var calls = 0
    private let data: Data
    private var failing: Bool
    private let delay: Duration

    init(data: Data, failing: Bool = false, delay: Duration = .zero) {
        self.data = data
        self.failing = failing
        self.delay = delay
    }

    func setFailing(_ value: Bool) {
        failing = value
    }

    func data(for url: URL) async throws -> Data {
        calls += 1
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        if failing {
            throw CountingError.unavailable
        }
        return data
    }
}

private enum CountingError: Error {
    case unavailable
}
