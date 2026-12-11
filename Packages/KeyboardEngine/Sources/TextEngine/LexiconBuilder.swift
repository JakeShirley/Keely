import Foundation

/// Compiles a `word<TAB>freq` list (+ optional `prev<TAB>next<TAB>weight`
/// bigrams) into the memory-mappable "KLX1" format read by `Lexicon`.
///
/// Layout (little-endian):
/// ```
/// header  : magic u32 | entryCount u32 | entriesOff u32 | stringsOff u32
///           | stringsLen u32 | bigramCount u32 | bigramsOff u32 | reserved u32
/// entries : keyOff u32 | wordOff u32 | keyLen u8 | wordLen u8 | freq u16   (sorted by key, then freq desc)
/// bigrams : prevOff u32 | nextOff u32 | prevLen u8 | nextLen u8 | weight u16 (sorted by prev)
/// strings : raw UTF-8 bytes
/// ```
/// Works on raw bytes rather than `String`s to keep the transient memory of a
/// first-launch compile small inside the extension.
public enum LexiconBuilder {
    private struct Entry { var keyOff: UInt32; var keyLen: UInt8; var wordOff: UInt32; var wordLen: UInt8; var freq: UInt16 }
    private struct Bigram { var prevOff: UInt32; var prevLen: UInt8; var nextOff: UInt32; var nextLen: UInt8; var weight: UInt16 }

    public static func build(words: [(String, Int)], bigrams: [(String, String, Int)] = []) -> Data {
        let w = words.map { "\($0.0)\t\($0.1)" }.joined(separator: "\n")
        let b = bigrams.map { "\($0.0)\t\($0.1)\t\($0.2)" }.joined(separator: "\n")
        return build(wordsTSV: Data(w.utf8), bigramsTSV: Data(b.utf8))
    }

    public static func build(wordsTSV: Data, bigramsTSV: Data? = nil) -> Data {
        var strings: [UInt8] = []
        strings.reserveCapacity(wordsTSV.count * 2)
        var entries: [Entry] = []
        var bigrams: [Bigram] = []

        func append(_ bytes: UnsafeRawBufferPointer) -> UInt32 {
            let off = UInt32(strings.count)
            strings.append(contentsOf: bytes)
            return off
        }
        func append(_ bytes: [UInt8]) -> UInt32 {
            let off = UInt32(strings.count)
            strings.append(contentsOf: bytes)
            return off
        }

        wordsTSV.withUnsafeBytes { raw in
            forEachLine(raw) { line in
                let cols = split(line)
                guard cols.count >= 2, cols[0].count > 0, cols[0].count < 256 else { return }
                let key = LexiconKey.fold(utf8: cols[0])
                guard !key.isEmpty, key.count < 256 else { return }
                let freq = UInt16(clamping: parseInt(cols[1]))
                let wordOff: UInt32
                let keyOff: UInt32
                if key.elementsEqual(cols[0]) {
                    keyOff = append(cols[0]); wordOff = keyOff
                } else {
                    keyOff = append(key); wordOff = append(cols[0])
                }
                entries.append(Entry(keyOff: keyOff, keyLen: UInt8(key.count), wordOff: wordOff, wordLen: UInt8(cols[0].count), freq: max(1, freq)))
            }
        }

        if let bigramsTSV {
            bigramsTSV.withUnsafeBytes { raw in
                forEachLine(raw) { line in
                    let cols = split(line)
                    guard cols.count >= 3, cols[0].count < 256, cols[1].count < 256, !cols[1].isEmpty else { return }
                    let prev = cols[0].elementsEqual("<s>".utf8) ? Array("<s>".utf8) : LexiconKey.fold(utf8: cols[0])
                    let prevOff = append(prev)
                    let nextOff = append(cols[1])
                    bigrams.append(Bigram(prevOff: prevOff, prevLen: UInt8(prev.count), nextOff: nextOff, nextLen: UInt8(cols[1].count), weight: UInt16(clamping: parseInt(cols[2]))))
                }
            }
        }

        strings.withUnsafeBufferPointer { s in
            func less(_ aOff: UInt32, _ aLen: UInt8, _ bOff: UInt32, _ bLen: UInt8) -> Int {
                let a = Int(aOff), b = Int(bOff), n = min(Int(aLen), Int(bLen))
                for i in 0 ..< n where s[a + i] != s[b + i] { return s[a + i] < s[b + i] ? -1 : 1 }
                return Int(aLen) - Int(bLen)
            }
            entries.sort {
                let c = less($0.keyOff, $0.keyLen, $1.keyOff, $1.keyLen)
                if c != 0 { return c < 0 }
                if $0.freq != $1.freq { return $0.freq > $1.freq }
                return less($0.wordOff, $0.wordLen, $1.wordOff, $1.wordLen) < 0
            }
            bigrams.sort {
                let c = less($0.prevOff, $0.prevLen, $1.prevOff, $1.prevLen)
                return c != 0 ? c < 0 : $0.weight > $1.weight
            }
        }

        let entriesOff = Lexicon.headerSize
        let bigramsOff = entriesOff + entries.count * Lexicon.entrySize
        let stringsOff = bigramsOff + bigrams.count * Lexicon.bigramSize
        var out = Data(capacity: stringsOff + strings.count)
        func put32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { out.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        put32(Int(Lexicon.magic)); put32(entries.count); put32(entriesOff); put32(stringsOff)
        put32(strings.count); put32(bigrams.count); put32(bigramsOff); put32(0)
        for e in entries {
            put32(Int(e.keyOff)); put32(Int(e.wordOff)); out.append(e.keyLen); out.append(e.wordLen); put16(e.freq)
        }
        for b in bigrams {
            put32(Int(b.prevOff)); put32(Int(b.nextOff)); out.append(b.prevLen); out.append(b.nextLen); put16(b.weight)
        }
        out.append(contentsOf: strings)
        return out
    }

    private static func forEachLine(_ raw: UnsafeRawBufferPointer, _ body: (UnsafeRawBufferPointer) -> Void) {
        var start = 0
        let n = raw.count
        while start < n {
            var end = start
            while end < n, raw[end] != 0x0A { end += 1 }
            var lineEnd = end
            if lineEnd > start, raw[lineEnd - 1] == 0x0D { lineEnd -= 1 }
            if lineEnd > start, raw[start] != 0x23 { // skip "#" comments
                body(UnsafeRawBufferPointer(rebasing: raw[start ..< lineEnd]))
            }
            start = end + 1
        }
    }

    private static func split(_ line: UnsafeRawBufferPointer) -> [UnsafeRawBufferPointer] {
        var cols: [UnsafeRawBufferPointer] = []
        var s = 0
        for i in 0 ..< line.count where line[i] == 0x09 {
            cols.append(UnsafeRawBufferPointer(rebasing: line[s ..< i])); s = i + 1
        }
        cols.append(UnsafeRawBufferPointer(rebasing: line[s ..< line.count]))
        return cols
    }

    private static func parseInt(_ bytes: UnsafeRawBufferPointer) -> Int {
        var v = 0
        for b in bytes where b >= 0x30 && b <= 0x39 { v = v * 10 + Int(b - 0x30) }
        return v
    }
}
