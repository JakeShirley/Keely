import Foundation
import TextEngine

/// US place names with locations (format "KPL1", built by
/// Tools/dictgen/places.py from public-domain Census and USGS GNIS data).
///
/// Used only by the container app: it turns the user's approximate location
/// into a short `NearbyPlaces` list for the keyboard, so the keyboard never
/// needs location access or this file.
public final class PlaceIndex: @unchecked Sendable {
    public enum LoadError: Error { case badHeader, truncated }

    struct Entry {
        var lat: Double
        var lon: Double
        var word: Int
        /// log10 of population (or a population-equivalent for natural features).
        var importance: Double
    }

    private let pool: [UInt8]
    private let wordStarts: [Int]
    private let entries: [Entry]

    public var wordCount: Int { wordStarts.count - 1 }
    public var entryCount: Int { entries.count }

    public static func bundled() -> PlaceIndex? {
        guard let url = Bundle.module.url(forResource: "us_places", withExtension: "kpl"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return try? PlaceIndex(data: data)
    }

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        func u32(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 | Int(bytes[o + 2]) << 16 | Int(bytes[o + 3]) << 24 }
        func i16(_ o: Int) -> Int { Int(Int16(bitPattern: UInt16(bytes[o]) | UInt16(bytes[o + 1]) << 8)) }
        guard bytes.count >= 16, bytes[0 ..< 4] == [0x4B, 0x50, 0x4C, 0x31] else { throw LoadError.badHeader } // "KPL1"
        let wordCount = u32(4), entryCount = u32(8), poolSize = u32(12)
        let entriesOffset = 16 + poolSize
        guard bytes.count == entriesOffset + entryCount * 10 else { throw LoadError.truncated }

        pool = Array(bytes[16 ..< entriesOffset])
        var starts = [0]
        starts.reserveCapacity(wordCount + 1)
        for (i, b) in pool.enumerated() where b == 0x0A { starts.append(i + 1) }
        starts.append(pool.count + 1)
        guard starts.count == wordCount + 1 else { throw LoadError.truncated }
        wordStarts = starts

        var list: [Entry] = []
        list.reserveCapacity(entryCount)
        for i in 0 ..< entryCount {
            let o = entriesOffset + i * 10
            let word = u32(o + 4)
            guard word < wordCount else { throw LoadError.truncated }
            list.append(Entry(lat: Double(i16(o)) / 100, lon: Double(i16(o + 2)) / 100, word: word,
                              importance: Double(bytes[o + 8]) / 36))
        }
        entries = list
    }

    func word(_ i: Int) -> String {
        String(decoding: pool[wordStarts[i] ..< wordStarts[i + 1] - 1], as: UTF8.self)
    }

    /// Place names ranked by importance minus distance: a town of 10,000
    /// (importance 4) 40 km away scores 3; a creek (2.5) 60 km away scores 1.
    public func nearby(latitude: Double, longitude: Double, radiusKm: Double = 150, limit: Int = 500,
                       now: Date = Date()) -> NearbyPlaces {
        let kmPerDegree = 111.2
        let cosLat = cos(latitude * .pi / 180)
        let latSpan = radiusKm / kmPerDegree
        var best: [Int: Double] = [:]
        for e in entries where abs(e.lat - latitude) <= latSpan {
            let dy = (e.lat - latitude) * kmPerDegree
            var dLon = abs(e.lon - longitude)
            if dLon > 180 { dLon = 360 - dLon }
            let dx = dLon * kmPerDegree * cosLat
            let d = (dx * dx + dy * dy).squareRoot()
            guard d <= radiusKm else { continue }
            let score = e.importance - d / Self.kmPerImportancePoint
            if score > Self.minScore, best[e.word].map({ $0 < score }) ?? true { best[e.word] = score }
        }
        let ranked = best.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit)
        let places = ranked.map { i, score in
            NearbyPlaces.Place(word: word(i), weight: min(1, (score - Self.minScore) / 4))
        }
        return NearbyPlaces(places: places, updated: now)
    }

    static let kmPerImportancePoint = 40.0
    static let minScore = 1.0
}
