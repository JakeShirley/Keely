import Foundation

/// GIPHY API v1 (https://developers.giphy.com/docs/api/endpoint).
public final class GiphyProvider: GifProvider, @unchecked Sendable {
    public let apiKey: String
    public var rating = "pg-13"
    public var language = "en"
    private let session: URLSession
    private let base = URL(string: "https://api.giphy.com/v1")!

    public init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public var name: String { "GIPHY" }
    public var attribution: String { "Powered by GIPHY" }
    public var isConfigured: Bool { !apiKey.isEmpty }

    public func trending(cursor: String?, limit: Int) async throws -> GifPage {
        try await page(path: "gifs/trending", query: [:], cursor: cursor, limit: limit)
    }

    public func search(_ query: String, cursor: String?, limit: Int) async throws -> GifPage {
        try await page(path: "gifs/search", query: ["q": query, "lang": language], cursor: cursor, limit: limit)
    }

    public func trendingTerms() async throws -> [String] {
        let data = try await get(path: "trending/searches", query: [:])
        guard let r = try? JSONDecoder().decode(TermsResponse.self, from: data) else { throw GifError.decoding }
        return r.data
    }

    public func registerShare(_ item: GifItem) async {
        guard let url = item.onSentURL else { return }
        _ = try? await session.data(from: url)
    }

    // MARK: Internals

    func makeURL(path: String, query: [String: String]) -> URL {
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "api_key", value: apiKey)]
        items += query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        c.queryItems = items
        return c.url!
    }

    private func get(path: String, query: [String: String]) async throws -> Data {
        guard isConfigured else { throw GifError.notConfigured }
        let (data, response) = try await session.data(from: makeURL(path: path, query: query))
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) { throw GifError.http(http.statusCode) }
        return data
    }

    private func page(path: String, query: [String: String], cursor: String?, limit: Int) async throws -> GifPage {
        var q = query
        q["limit"] = String(limit)
        q["offset"] = cursor ?? "0"
        q["rating"] = rating
        q["bundle"] = "messaging_non_clips"
        let data = try await get(path: path, query: q)
        return try Self.decodePage(data, offset: Int(cursor ?? "0") ?? 0)
    }

    static func decodePage(_ data: Data, offset: Int) throws -> GifPage {
        guard let r = try? JSONDecoder().decode(Response.self, from: data) else { throw GifError.decoding }
        let items = r.data.compactMap { $0.item }
        let consumed = offset + (r.pagination?.count ?? r.data.count)
        let more = r.pagination.map { consumed < $0.total_count } ?? false
        return GifPage(items: items, next: more && !r.data.isEmpty ? String(consumed) : nil)
    }

    struct TermsResponse: Decodable { var data: [String] }

    struct Response: Decodable {
        var data: [Gif]
        var pagination: Pagination?
    }

    struct Pagination: Decodable { var total_count: Int; var count: Int; var offset: Int }

    struct Image: Decodable {
        var url: String?
        var width: String?
        var height: String?
        var size: String?

        var rendition: GifRendition? {
            guard let url, let u = URL(string: url), let w = Int(width ?? ""), let h = Int(height ?? "") else { return nil }
            return GifRendition(url: u, width: w, height: h, byteSize: size.flatMap { Int($0) })
        }
    }

    struct Gif: Decodable {
        var id: String
        var title: String?
        var images: [String: Image]
        var analytics: Analytics?

        struct Analytics: Decodable {
            var onsent: Ping?
            struct Ping: Decodable { var url: String }
        }

        var item: GifItem? {
            let preview = images["fixed_width_downsampled"]?.rendition ?? images["fixed_width"]?.rendition
            let share = images["downsized"]?.rendition ?? images["original"]?.rendition ?? preview
            guard let preview, let share else { return nil }
            return GifItem(id: id, title: title ?? "", preview: preview, share: share,
                           onSentURL: analytics?.onsent.flatMap { URL(string: $0.url) })
        }
    }
}

/// Tenor API v2-compatible backend. Klipy offers a Tenor-compatible API, so
/// switching providers is a base URL and key change.
public final class TenorCompatibleProvider: GifProvider, @unchecked Sendable {
    public let apiKey: String
    public let baseURL: URL
    public let name: String
    public let attribution: String
    private let session: URLSession

    public init(name: String, attribution: String, baseURL: URL, apiKey: String, session: URLSession = .shared) {
        self.name = name; self.attribution = attribution; self.baseURL = baseURL; self.apiKey = apiKey; self.session = session
    }

    /// Klipy's Tenor-compatible endpoint. Confirm the base URL against your Klipy partner panel.
    public static func klipy(apiKey: String, session: URLSession = .shared) -> TenorCompatibleProvider {
        TenorCompatibleProvider(name: "KLIPY", attribution: "Powered by KLIPY", baseURL: URL(string: "https://api.klipy.com/v2")!, apiKey: apiKey, session: session)
    }

    public var isConfigured: Bool { !apiKey.isEmpty }

    public func trending(cursor: String?, limit: Int) async throws -> GifPage {
        try await page("featured", query: [:], cursor: cursor, limit: limit)
    }

    public func search(_ query: String, cursor: String?, limit: Int) async throws -> GifPage {
        try await page("search", query: ["q": query], cursor: cursor, limit: limit)
    }

    public func trendingTerms() async throws -> [String] {
        let data = try await get("trending_terms", query: ["limit": "12"])
        guard let r = try? JSONDecoder().decode(Terms.self, from: data) else { throw GifError.decoding }
        return r.results
    }

    public func registerShare(_ item: GifItem) async {
        _ = try? await get("registershare", query: ["id": item.id])
    }

    private func get(_ path: String, query: [String: String]) async throws -> Data {
        guard isConfigured else { throw GifError.notConfigured }
        var c = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "key", value: apiKey), URLQueryItem(name: "media_filter", value: "tinygif,gif")]
            + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, response) = try await session.data(from: c.url!)
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) { throw GifError.http(http.statusCode) }
        return data
    }

    private func page(_ path: String, query: [String: String], cursor: String?, limit: Int) async throws -> GifPage {
        var q = query
        q["limit"] = String(limit)
        if let cursor { q["pos"] = cursor }
        return try Self.decodePage(try await get(path, query: q))
    }

    static func decodePage(_ data: Data) throws -> GifPage {
        guard let r = try? JSONDecoder().decode(Response.self, from: data) else { throw GifError.decoding }
        let items: [GifItem] = r.results.compactMap { g in
            guard let tiny = g.media_formats["tinygif"]?.rendition else { return nil }
            let share = g.media_formats["gif"]?.rendition ?? tiny
            return GifItem(id: g.id, title: g.content_description ?? "", preview: tiny, share: share)
        }
        return GifPage(items: items, next: (r.next?.isEmpty ?? true) ? nil : r.next)
    }

    struct Terms: Decodable { var results: [String] }
    struct Response: Decodable { var results: [Result]; var next: String? }
    struct Result: Decodable { var id: String; var content_description: String?; var media_formats: [String: Media] }
    struct Media: Decodable {
        var url: String; var dims: [Int]?; var size: Int?
        var rendition: GifRendition? {
            guard let u = URL(string: url) else { return nil }
            return GifRendition(url: u, width: dims?.first ?? 1, height: dims?.last ?? 1, byteSize: size)
        }
    }
}
