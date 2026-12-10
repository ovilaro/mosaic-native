import Foundation

@testable import MosaicCore

/// A `URLProtocol` stub for the fast lane: no third-party test dependency, full
/// control over status, headers, body and delay.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        var status: Int
        var headers: [String: String]
        var body: Data
        var delay: Duration

        init(
            status: Int = 200,
            headers: [String: String] = ["Content-Type": "application/json"],
            body: Data = Data(),
            delay: Duration = .zero
        ) {
            self.status = status
            self.headers = headers
            self.body = body
            self.delay = delay
        }

        init(status: Int = 200, json: String, delay: Duration = .zero) {
            self.init(status: status, body: Data(json.utf8), delay: delay)
        }
    }

    typealias Handler = @Sendable (URLRequest) async throws -> Reply

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var handler: Handler?

        func install(_ handler: Handler?) {
            lock.lock()
            self.handler = handler
            lock.unlock()
        }

        func current() -> Handler? {
            lock.lock()
            defer { lock.unlock() }
            return handler
        }
    }

    private final class ClientBox: @unchecked Sendable {
        let client: URLProtocolClient?

        init(_ client: URLProtocolClient?) {
            self.client = client
        }
    }

    private static let state = State()

    static func install(_ handler: @escaping Handler) {
        state.install(handler)
    }

    static func reset() {
        state.install(nil)
    }

    /// A session that routes every request through the installed handler.
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.state.current() else {
            client?.urlProtocol(self, didFailWithError: APIError.invalidURL)
            return
        }

        let box = ClientBox(client)
        let request = self.request

        Task {
            do {
                let reply = try await handler(request)
                if reply.delay > .zero {
                    try await Task.sleep(for: reply.delay)
                }
                guard
                    let url = request.url,
                    let response = HTTPURLResponse(
                        url: url,
                        statusCode: reply.status,
                        httpVersion: nil,
                        headerFields: reply.headers
                    )
                else {
                    throw APIError.invalidURL
                }
                box.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                box.client?.urlProtocol(self, didLoad: reply.body)
                box.client?.urlProtocolDidFinishLoading(self)
            } catch {
                box.client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}

// MARK: - Captured request

struct CapturedRequest: Sendable {
    var method: String?
    var url: URL?
    var path: String?
    var query: [String: String]
    var headers: [String: String]
    var body: String

    init(_ request: URLRequest) {
        method = request.httpMethod
        url = request.url
        headers = request.allHTTPHeaderFields ?? [:]
        body = String(decoding: request.stubBody, as: UTF8.self)

        if let url = request.url {
            path = url.path
            var items: [String: String] = [:]
            for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
                items[item.name] = item.value ?? ""
            }
            query = items
        } else {
            path = nil
            query = [:]
        }
    }
}

extension URLRequest {
    /// URLSession moves the body into a stream before the protocol sees it.
    var stubBody: Data {
        if let body = httpBody {
            return body
        }
        guard let stream = httpBodyStream else { return Data() }

        stream.open()
        defer { stream.close() }

        var data = Data()
        let size = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }

        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: size)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

// MARK: - Thread-safe records

final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    @discardableResult
    func increment(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let next = (counts[key] ?? 0) + 1
        counts[key] = next
        return next
    }

    func value(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts[key] ?? 0
    }
}

final class LockedRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [CapturedRequest] = []

    func append(_ request: CapturedRequest) {
        lock.lock()
        requests.append(request)
        lock.unlock()
    }

    var all: [CapturedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }
}

final class LockedDate: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(_ date: Date) {
        self.date = date
    }

    var now: Date {
        get {
            lock.lock()
            defer { lock.unlock() }
            return date
        }
        set {
            lock.lock()
            date = newValue
            lock.unlock()
        }
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
