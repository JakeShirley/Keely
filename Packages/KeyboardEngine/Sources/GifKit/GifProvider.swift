import Foundation

public struct GifRendition: Codable, Hashable, Sendable {
    public var url: URL
    public var width: Int
    public var height: Int
    public var byteSize: Int?

    public init(url: URL, width: Int, height: Int, byteSize: Int? = nil) {
        self.url = url; self.width = width; self.height = height; self.byteSize = byteSize
    }

    public var aspectRatio: Double { height > 0 ? Double(width) / Double(height) : 1 }
}

public struct GifItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// Small animated rendition for the grid (~200 px wide).
    public var preview: GifRendition
    /// Rendition copied to the pasteboard when shared (kept under a few MB).
    public var share: GifRendition
    /// Provider analytics URL to ping when the GIF is shared (Giphy "onsent").
    public var onSentURL: URL?

    public init(id: String, title: String, preview: GifRendition, share: GifRendition, onSentURL: URL? = nil) {
        self.id = id; self.title = title; self.preview = preview; self.share = share; self.onSentURL = onSentURL
    }
}

public struct GifPage: Sendable, Equatable {
    public var items: [GifItem]
    /// Opaque cursor for the next page, nil at the end.
    public var next: String?
    public init(items: [GifItem], next: String?) { self.items = items; self.next = next }
}

public enum GifError: Error, Equatable {
    case notConfigured
    case noFullAccess
    case http(Int)
    case decoding
}

/// A GIF search backend. The keyboard only talks to this protocol, so the
/// backend can be swapped between Giphy and Klipy (or any Tenor-v2-compatible API).
public protocol GifProvider: AnyObject, Sendable {
    var name: String { get }
    /// Attribution required by the provider's terms, e.g. "Powered by GIPHY".
    var attribution: String { get }
    var isConfigured: Bool { get }
    func trending(cursor: String?, limit: Int) async throws -> GifPage
    func search(_ query: String, cursor: String?, limit: Int) async throws -> GifPage
    /// Suggested hashtags for the chip bar.
    func trendingTerms() async throws -> [String]
    /// Report a share to the provider (required by most terms of service).
    func registerShare(_ item: GifItem) async
}

/// Used when no API key is configured: the panel shows an explanation.
public final class UnconfiguredGifProvider: GifProvider {
    public init() {}
    public var name: String { "None" }
    public var attribution: String { "" }
    public var isConfigured: Bool { false }
    public func trending(cursor: String?, limit: Int) async throws -> GifPage { throw GifError.notConfigured }
    public func search(_ query: String, cursor: String?, limit: Int) async throws -> GifPage { throw GifError.notConfigured }
    public func trendingTerms() async throws -> [String] { throw GifError.notConfigured }
    public func registerShare(_ item: GifItem) async {}
}

public enum GifProviderFactory {
    /// Reads `GiphyAPIKey` / `KlipyAPIKey` from Info.plist (populated from the
    /// git-ignored Config/Secrets.xcconfig). Giphy is the default backend.
    public static func make(bundle: Bundle = .main, session: URLSession = .shared) -> GifProvider {
        func key(_ name: String) -> String? {
            guard let v = bundle.object(forInfoDictionaryKey: name) as? String else { return nil }
            let trimmed = v.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
        }
        if let giphy = key("GiphyAPIKey") { return GiphyProvider(apiKey: giphy, session: session) }
        if let klipy = key("KlipyAPIKey") { return TenorCompatibleProvider.klipy(apiKey: klipy, session: session) }
        return UnconfiguredGifProvider()
    }
}
