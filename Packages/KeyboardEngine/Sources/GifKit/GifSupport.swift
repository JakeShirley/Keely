import Foundation

/// Bounded in-memory cache for GIF bytes. Animated GIFs are decoded frame by
/// frame at display time (see the extension's GifCell), so only compressed
/// bytes live here, capped well inside the extension's memory budget.
public final class GifDataCache: @unchecked Sendable {
    private let cache = NSCache<NSURL, NSData>()
    private let session: URLSession
    private var inflight: [URL: Task<Data, Error>] = [:]
    private let lock = NSLock()

    public init(totalCostLimit: Int = 6 * 1024 * 1024, session: URLSession = .shared) {
        cache.totalCostLimit = totalCostLimit
        self.session = session
    }

    public func cached(_ url: URL) -> Data? { cache.object(forKey: url as NSURL) as Data? }

    public func data(for url: URL) async throws -> Data {
        if let d = cached(url) { return d }
        let task: Task<Data, Error> = lock.withLock {
            if let t = inflight[url] { return t }
            let t = Task { () throws -> Data in
                let (data, response) = try await self.session.data(from: url)
                if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) { throw GifError.http(http.statusCode) }
                return data
            }
            inflight[url] = t
            return t
        }
        defer { lock.withLock { inflight[url] = nil } }
        let data = try await task.value
        cache.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
        return data
    }

    public func removeAll() { cache.removeAllObjects() }
}

/// Recently shared GIFs (the "RECENTLY USED" chip), stored locally.
public final class GifRecents {
    static let key = "gif.recents.v1"
    public static let capacity = 30
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var items: [GifItem] {
        guard let d = defaults.data(forKey: Self.key), let items = try? JSONDecoder().decode([GifItem].self, from: d) else { return [] }
        return items
    }

    public func record(_ item: GifItem) {
        var all = items
        all.removeAll { $0.id == item.id }
        all.insert(item, at: 0)
        defaults.set(try? JSONEncoder().encode(Array(all.prefix(Self.capacity))), forKey: Self.key)
    }

    public func clear() { defaults.removeObject(forKey: Self.key) }
}

/// Default hashtag chips shown before trending terms load (reference panel:
/// RECENTLY USED, TRENDING, #HUGS, #OK, #PLEASE, #THANK YOU, ...).
public enum GifChips {
    public static let defaults = ["hugs", "ok", "please", "thank you", "happy", "love", "lol", "yes", "no", "sad", "wow", "congrats"]
}
