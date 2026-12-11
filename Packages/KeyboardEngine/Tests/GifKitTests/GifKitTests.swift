import XCTest
@testable import GifKit

/// Serves canned responses so provider tests never touch the network.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var requests: [URL] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request.url!)
        let (status, data) = Self.handler?(request) ?? (404, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class GifKitTests: XCTestCase {
    var session: URLSession!

    override func setUp() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: config)
        StubURLProtocol.requests = []
    }

    func fixture(_ name: String) -> Data {
        try! Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
    }

    func testGiphyDecoding() throws {
        let page = try GiphyProvider.decodePage(fixture("giphy_trending"), offset: 0)
        XCTAssertEqual(page.items.map(\.id), ["abc123", "def456"], "items without renditions are skipped")
        let first = page.items[0]
        XCTAssertEqual(first.preview.url.lastPathComponent, "200w_d.gif")
        XCTAssertEqual(first.share.url.lastPathComponent, "giphy-downsized.gif")
        XCTAssertEqual(first.preview.aspectRatio, 200.0 / 150.0, accuracy: 0.001)
        XCTAssertNotNil(first.onSentURL)
        XCTAssertEqual(page.items[1].share, page.items[1].preview, "falls back to the preview rendition")
        XCTAssertEqual(page.next, "3")
    }

    func testGiphyRequestsAndErrors() async throws {
        let provider = GiphyProvider(apiKey: "KEY", session: session)
        let data = fixture("giphy_trending")
        StubURLProtocol.handler = { _ in (200, data) }
        let page = try await provider.search("thank you", cursor: "24", limit: 24)
        XCTAssertEqual(page.items.count, 2)
        let url = try XCTUnwrap(StubURLProtocol.requests.last)
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(url.path, "/v1/gifs/search")
        XCTAssertTrue(q.contains(URLQueryItem(name: "q", value: "thank you")))
        XCTAssertTrue(q.contains(URLQueryItem(name: "offset", value: "24")))
        XCTAssertTrue(q.contains(URLQueryItem(name: "rating", value: "pg-13")))

        StubURLProtocol.handler = { _ in (429, Data()) }
        do { _ = try await provider.trending(cursor: nil, limit: 10); XCTFail() } catch { XCTAssertEqual(error as? GifError, .http(429)) }
        StubURLProtocol.handler = { _ in (200, Data("nope".utf8)) }
        do { _ = try await provider.trending(cursor: nil, limit: 10); XCTFail() } catch { XCTAssertEqual(error as? GifError, .decoding) }
    }

    func testTenorCompatibleDecoding() throws {
        let page = try TenorCompatibleProvider.decodePage(fixture("tenor_search"))
        XCTAssertEqual(page.items.first?.title, "Cat hug")
        XCTAssertEqual(page.items.first?.preview.width, 220)
        XCTAssertEqual(page.items.first?.share.url.lastPathComponent, "full.gif")
        XCTAssertEqual(page.next, "CAgQ")
    }

    func testUnconfiguredProviderDegradesGracefully() async {
        let p = UnconfiguredGifProvider()
        XCTAssertFalse(p.isConfigured)
        do { _ = try await p.trending(cursor: nil, limit: 1); XCTFail() } catch { XCTAssertEqual(error as? GifError, .notConfigured) }
        XCTAssertFalse(GiphyProvider(apiKey: "").isConfigured)
        XCTAssertFalse(GifProviderFactory.make(bundle: Bundle(for: Self.self)).isConfigured)
    }

    func testRecents() {
        let r = GifRecents(defaults: UserDefaults(suiteName: "gif-\(UUID())")!)
        let item = try! GiphyProvider.decodePage(fixture("giphy_trending"), offset: 0).items[0]
        r.record(item); r.record(item)
        XCTAssertEqual(r.items.count, 1)
        r.clear()
        XCTAssertTrue(r.items.isEmpty)
    }

    func testDataCacheDeduplicatesAndCaches() async throws {
        let cache = GifDataCache(totalCostLimit: 1024 * 1024, session: session)
        StubURLProtocol.handler = { _ in (200, Data(repeating: 7, count: 100)) }
        let url = URL(string: "https://media.example.com/a.gif")!
        let d1 = try await cache.data(for: url)
        let d2 = try await cache.data(for: url)
        XCTAssertEqual(d1, d2)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        XCTAssertNotNil(cache.cached(url))
    }
}
