import Foundation

/// Place names near the user. The container app ranks them from its bundled
/// place index and the user's approximate location (PlaceKit), then shares
/// them with the keyboard through the App Group. The keyboard never sees the
/// location itself, only the names.
public struct NearbyPlaces: Codable, Equatable, Sendable {
    public struct Place: Codable, Equatable, Sendable {
        public var word: String
        /// 0...1, higher for bigger and closer places.
        public var weight: Double

        public init(word: String, weight: Double) {
            self.word = word; self.weight = weight
        }
    }

    public var places: [Place]
    public var updated: Date?

    public init(places: [Place] = [], updated: Date? = nil) {
        self.places = places; self.updated = updated
    }

    public static let empty = NearbyPlaces()
}

/// Lookup structure the suggestion engine builds from `NearbyPlaces`.
struct NearbyWords {
    struct Entry {
        var word: String
        var key: [UInt8]
        var freq: Int
        /// Already in the lexicon, so the trie search finds its corrections.
        var inLexicon: Bool
    }

    /// Sorted by key for prefix lookups.
    private(set) var entries: [Entry] = []
    private var byLowercased: [String: Int] = [:]

    static let empty = NearbyWords()

    init() {}

    init(_ places: NearbyPlaces, lexicon: Lexicon) {
        var best: [String: (word: String, weight: Double)] = [:]
        for p in places.places where !p.word.isEmpty {
            let lower = p.word.lowercased()
            if best[lower].map({ $0.weight < p.weight }) ?? true { best[lower] = (p.word, p.weight) }
        }
        entries = best.values.map { word, weight in
            let key = LexiconKey.fold(word)
            let inLexicon = lexicon.exactMatches(key).contains { lexicon.word(at: $0).lowercased() == word.lowercased() }
            return Entry(word: word, key: key, freq: Self.frequency(weight: weight), inLexicon: inLexicon)
        }.sorted { $0.key.lexicographicallyPrecedes($1.key) }
        for (i, e) in entries.enumerated() { byLowercased[e.word.lowercased()] = i }
    }

    /// Lexicon-scale frequency (ln ~4.5-7): enough to win a correction or
    /// completion over rare words, never over everyday ones (ln ~8-11).
    static func frequency(weight: Double) -> Int {
        Int(exp(4.5 + 2.5 * min(1, max(0, weight))))
    }

    var isEmpty: Bool { entries.isEmpty }

    func entry(lowercased word: String) -> Entry? {
        byLowercased[word].map { entries[$0] }
    }

    /// Entries whose key starts with `prefix`.
    func withPrefix(_ prefix: [UInt8]) -> ArraySlice<Entry> {
        var lo = 0, hi = entries.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if entries[mid].key.lexicographicallyPrecedes(prefix) { lo = mid + 1 } else { hi = mid }
        }
        var end = lo
        while end < entries.count, entries[end].key.starts(with: prefix) { end += 1 }
        return entries[lo ..< end]
    }
}
