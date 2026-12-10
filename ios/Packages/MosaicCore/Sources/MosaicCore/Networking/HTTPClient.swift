import Foundation
import os

/// Every network failure is typed; nothing in this layer throws a raw
/// `URLSession` error and nothing calls `fatalError` (docs/ios-plan.md §11).
public enum APIError: Error, Equatable, Sendable {
    case invalidURL
    case timeout
    case cancelled
    case transport(String)
    case httpStatus(Int)
    case unauthorized
    case decoding(String)
}

extension APIError: LocalizedError {
    /// Copy the UI can show directly; the underlying detail stays in the case.
    public var errorDescription: String? {
        switch self {
        case .invalidURL, .decoding:
            "The service returned something Mosaic could not read."
        case .timeout:
            "The request timed out."
        case .cancelled:
            "The request was cancelled."
        case .transport:
            "Couldn't reach the service."
        case .httpStatus:
            "The service returned an error."
        case .unauthorized:
            "The service refused the request."
        }
    }
}

/// The only URLSession wrapper in `MosaicCore`: one timeout policy, one place
/// that maps transport failures to `APIError`, one logger that never records a
/// token or a payload.
public struct HTTPClient: Sendable {
    public static let defaultTimeout: TimeInterval = 10

    public let session: URLSession

    public init(session: URLSession = HTTPClient.makeSession()) {
        self.session = session
    }

    /// A session with the contract's 10 s timeout. Tests inject their own.
    public static func makeSession(
        timeout: TimeInterval = HTTPClient.defaultTimeout
    ) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.transport("non-HTTP response")
            }
            return (data, http)
        } catch let error as APIError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw APIError.timeout
            case .cancelled: throw APIError.cancelled
            default: throw APIError.transport(error.localizedDescription)
            }
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }
}

public extension HTTPURLResponse {
    func expectSuccess() throws {
        guard (200..<300).contains(statusCode) else {
            if statusCode == 401 { throw APIError.unauthorized }
            throw APIError.httpStatus(statusCode)
        }
    }
}

/// Shared diagnostics. Hosts, paths and status codes are fine; query strings,
/// headers, tokens and bodies are never logged.
enum NetworkLog {
    private static let logger = Logger(subsystem: "app.mosaic-native.ios", category: "network")

    static func failure(_ operation: String, error: APIError) {
        let reason = String(describing: error)
        logger.error("\(operation, privacy: .public) failed: \(reason, privacy: .public)")
    }
}
