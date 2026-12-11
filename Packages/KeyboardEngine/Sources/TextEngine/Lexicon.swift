import Foundation

/// Folding used for every dictionary key and every typed word: lowercase,
/// diacritics removed, apostrophes dropped ("Don't" -> "dont", "Café" -> "cafe").
/// Matching on folded keys lets "dont" find "don't" and "im" find "I'm" at zero cost.
public enum LexiconKey {
    public static func fold(_ word: String) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(word.utf8.count)
        for scalar in word.unicodeScalars {
            appendFolded(scalar, to: &out)
        }
        return out
    }

    public static func fold(utf8 bytes: UnsafeRawBufferPointer) -> [UInt8] {
        var asciiOnly = true
        for b in bytes where b >= 0x80 { asciiOnly = false; break }
        if !asciiOnly {
            return fold(String(decoding: bytes, as: UTF8.self))
        }
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        for b in bytes {
            if b == 0x27 { continue }
            out.append((b >= 0x41 && b <= 0x5A) ? b + 0x20 : b)
        }
        return out
    }

    @inline(__always)
    static func appendFolded(_ scalar: Unicode.Scalar, to out: inout [UInt8]) {
        let v = scalar.value
        if v < 0x80 {
            let b = UInt8(v)
            if b == 0x27 { return }
            out.append((b >= 0x41 && b <= 0x5A) ? b + 0x20 : b)
            return
        }
        if v == 0x2019 || v == 0x2018 { return } // curly apostrophes
        let folded = String(scalar).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        out.append(contentsOf: folded.utf8)
    }
}

/// Read-only, memory-mapped word list ("KLX1" format, see `LexiconBuilder`).
///
/// The file is mapped with `.alwaysMapped`, so the dictionary costs address
/// space but almost no dirty memory. This keeps the extension well under its
/// jetsam limit, which is the main cause of "keyboard reverts to Apple keyboard".
public final class Lexicon: @unchecked Sendable {
    static let magic: UInt32 = 0x31584C4B // "KLX1" little-endian
    static let headerSize = 32
    static let entrySize = 12
    static let bigramSize = 12

    private let storage: NSData
    private let base: UnsafeRawBufferPointer
    public let count: Int
    private let entriesOffset: Int
    private let stringsOffset: Int
    private let bigramCount: Int
    private let bigramsOffset: Int

    public enum LoadError: Error { case badHeader, truncated }

    public convenience init(contentsOf url: URL) throws {
        try self.init(data: NSData(contentsOf: url, options: .alwaysMapped))
    }

    public init(data: NSData) throws {
        storage = data
        let raw = UnsafeRawBufferPointer(start: data.bytes, count: data.length)
        base = raw
        guard raw.count >= Self.headerSize else { throw LoadError.badHeader }
        func read32(_ off: Int) -> Int { Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: off, as: UInt32.self))) }
        guard UInt32(read32(0)) == Self.magic else { throw LoadError.badHeader }
        count = read32(4)
        entriesOffset = read32(8)
        stringsOffset = read32(12)
        let stringsLength = read32(16)
        bigramCount = read32(20)
        bigramsOffset = read32(24)
        guard entriesOffset + count * Self.entrySize <= raw.count,
              stringsOffset + stringsLength <= raw.count,
              bigramsOffset + bigramCount * Self.bigramSize <= raw.count
        else { throw LoadError.truncated }
    }

    // MARK: Entry access

    @inline(__always) private func u32(_ off: Int) -> Int {
        Int(UInt32(littleEndian: base.loadUnaligned(fromByteOffset: off, as: UInt32.self)))
    }
    @inline(__always) private func u16(_ off: Int) -> Int {
        Int(UInt16(littleEndian: base.loadUnaligned(fromByteOffset: off, as: UInt16.self)))
    }
    @inline(__always) private func u8(_ off: Int) -> Int { Int(base[off]) }

    @inline(__always) func keyLength(_ i: Int) -> Int { u8(entriesOffset + i * Self.entrySize + 8) }

    @inline(__always) func keyByte(_ i: Int, _ depth: Int) -> UInt8 {
        base[stringsOffset + u32(entriesOffset + i * Self.entrySize) + depth]
    }

    public func key(at i: Int) -> [UInt8] {
        let off = stringsOffset + u32(entriesOffset + i * Self.entrySize)
        return Array(UnsafeRawBufferPointer(rebasing: base[off ..< off + keyLength(i)]))
    }

    public func word(at i: Int) -> String {
        let e = entriesOffset + i * Self.entrySize
        let off = stringsOffset + u32(e + 4)
        let len = u8(e + 9)
        return String(decoding: UnsafeRawBufferPointer(rebasing: base[off ..< off + len]), as: UTF8.self)
    }

    public func frequency(at i: Int) -> Int { u16(entriesOffset + i * Self.entrySize + 10) }

    // MARK: Search

    /// Entries whose key starts with `prefix`, narrowed from `range` (whose
    /// entries must already share `prefix[0..<depth]`).
    public func range(forPrefix prefix: [UInt8], from depth: Int = 0, within range: Range<Int>? = nil) -> Range<Int> {
        var r = range ?? 0 ..< count
        var d = depth
        while d < prefix.count, !r.isEmpty {
            r = childRange(of: r, depth: d, byte: prefix[d])
            d += 1
        }
        return r
    }

    /// Sub-range of `r` whose key byte at `depth` equals `byte`.
    func childRange(of r: Range<Int>, depth: Int, byte: UInt8) -> Range<Int> {
        let lo = lowerBound(r, depth: depth) { $0 < byte }
        let hi = lowerBound(lo ..< r.upperBound, depth: depth) { $0 <= byte }
        return lo ..< hi
    }

    /// First index in `r` whose byte at `depth` does not satisfy `isBefore`
    /// (entries shorter than depth+1 count as "before").
    @inline(__always)
    private func lowerBound(_ r: Range<Int>, depth: Int, isBefore: (UInt8) -> Bool) -> Int {
        var lo = r.lowerBound, hi = r.upperBound
        while lo < hi {
            let mid = (lo + hi) >> 1
            if keyLength(mid) <= depth || isBefore(keyByte(mid, depth)) { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Entries in `r` whose key is exactly `depth` long (they sort first).
    func terminals(in r: Range<Int>, depth: Int) -> Range<Int> {
        var i = r.lowerBound
        while i < r.upperBound, keyLength(i) == depth { i += 1 }
        return r.lowerBound ..< i
    }

    /// Calls `body` for every distinct next byte below a node.
    func forEachChild(of r: Range<Int>, depth: Int, _ body: (UInt8, Range<Int>) -> Void) {
        var start = terminals(in: r, depth: depth).upperBound
        while start < r.upperBound {
            let b = keyByte(start, depth)
            let end = lowerBound(start ..< r.upperBound, depth: depth) { $0 <= b }
            body(b, start ..< end)
            start = end
        }
    }

    /// Indexes of entries whose folded key equals `key`.
    public func exactMatches(_ key: [UInt8]) -> Range<Int> {
        terminals(in: range(forPrefix: key), depth: key.count)
    }

    public func contains(word: String) -> Bool {
        exactMatches(LexiconKey.fold(word)).contains { self.word(at: $0) == word }
    }

    /// The `limit` most frequent entries in `r`, scanning at most `scanLimit` entries.
    public func topEntries(in r: Range<Int>, limit: Int, scanLimit: Int = 4000) -> [Int] {
        var best: [(Int, Int)] = []
        best.reserveCapacity(limit + 1)
        for i in r.prefix(scanLimit) {
            let f = frequency(at: i)
            if best.count < limit || f > best[best.count - 1].1 {
                let pos = best.firstIndex { $0.1 < f } ?? best.count
                best.insert((i, f), at: pos)
                if best.count > limit { best.removeLast() }
            }
        }
        return best.map(\.0)
    }

    // MARK: Bigrams

    /// Next-word predictions after `previous` (folded). Use "<s>" for sentence start.
    public func bigrams(after previous: String) -> [(word: String, weight: Int)] {
        let key = Array(previous.utf8)
        var lo = 0, hi = bigramCount
        while lo < hi {
            let mid = (lo + hi) >> 1
            if compare(bigramPrev(mid), key) < 0 { lo = mid + 1 } else { hi = mid }
        }
        var out: [(String, Int)] = []
        var i = lo
        while i < bigramCount, compare(bigramPrev(i), key) == 0 {
            let b = bigramsOffset + i * Self.bigramSize
            let nOff = stringsOffset + u32(b + 4)
            let nLen = u8(b + 9)
            let next = String(decoding: UnsafeRawBufferPointer(rebasing: base[nOff ..< nOff + nLen]), as: UTF8.self)
            out.append((next, u16(b + 10)))
            i += 1
        }
        return out.sorted { $0.1 > $1.1 }
    }

    private func bigramPrev(_ i: Int) -> UnsafeRawBufferPointer {
        let b = bigramsOffset + i * Self.bigramSize
        let off = stringsOffset + u32(b)
        return UnsafeRawBufferPointer(rebasing: base[off ..< off + u8(b + 8)])
    }

    private func compare(_ a: UnsafeRawBufferPointer, _ b: [UInt8]) -> Int {
        let n = min(a.count, b.count)
        for i in 0 ..< n where a[i] != b[i] { return a[i] < b[i] ? -1 : 1 }
        return a.count - b.count
    }
}
