import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// Read-only, memory-mapped quantized CIFG LSTM language model ("KLM1" format,
/// built by `Tools/lmgen/train_lm.py`).
///
/// Modeled on Gboard's on-device CIFG LSTM:
/// - Input/output embeddings are tied (`[vocabSize, embedDim]`) and quantized
///   per-row to `Int8` with `Float` scales.
/// - Weights stay memory-mapped via `.alwaysMapped`, keeping dirty RAM around
///   ~50 KB (just the cached log-probability vector for the current context).
/// - The model runs once per completed word; subsequent keystrokes in the same
///   word reuse the cached log-probabilities in O(1).
public final class NeuralLanguageModel: @unchecked Sendable {
    static let magic: UInt32 = 0x314D4C4B // "KLM1" little-endian
    static let headerSize = 64
    static let unkID = 0
    static let bosID = 1
    static let eosID = 2
    private static let tileRows = 64

    public enum LoadError: Error {
        case badHeader
        case unsupportedVersion
        case truncated
    }

    private struct QuantMatrix {
        let rows: Int
        let cols: Int
        let scalesOffset: Int
        let dataOffset: Int
    }

    private let storage: NSData
    private let base: UnsafeRawBufferPointer

    public let vocabSize: Int
    public let embedDim: Int
    public let hiddenDim: Int

    private let vocabTableOffset: Int
    private let foldedIndexOffset: Int
    private let stringsOffset: Int
    private let stringsLength: Int

    private let embedMat: QuantMatrix
    private let wihMat: QuantMatrix
    private let whhMat: QuantMatrix
    private let bhOffset: Int
    private let wprojMat: QuantMatrix
    private let bprojOffset: Int
    private let boutOffset: Int

    // Single-entry context cache: running the LSTM once per completed word
    // turns every mid-word keystroke into an O(1) array lookup.
    private let cacheLock = NSLock()
    private var cachedContext: [String]?
    private var cachedLogProbs: [Float] = []
    private var cachedTopPredictions: [(word: String, logProb: Float)] = []

    public convenience init(contentsOf url: URL) throws {
        try self.init(data: NSData(contentsOf: url, options: .alwaysMapped))
    }

    public init(data: NSData) throws {
        storage = data
        let raw = UnsafeRawBufferPointer(start: data.bytes, count: data.length)
        base = raw
        guard raw.count >= Self.headerSize else { throw LoadError.badHeader }

        func readU32(_ off: Int) -> Int {
            Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: off, as: UInt32.self)))
        }

        guard UInt32(readU32(0)) == Self.magic else { throw LoadError.badHeader }
        let version = readU32(4)
        guard version == 1 else { throw LoadError.unsupportedVersion }

        vocabSize = readU32(8)
        embedDim = readU32(12)
        hiddenDim = readU32(16)
        vocabTableOffset = readU32(20)
        foldedIndexOffset = readU32(24)
        stringsOffset = readU32(28)
        stringsLength = readU32(32)
        let weightsOffset = readU32(36)

        guard vocabSize >= 3, embedDim > 0, hiddenDim > 0 else { throw LoadError.badHeader }
        guard vocabTableOffset + vocabSize * 8 <= raw.count,
              foldedIndexOffset + vocabSize * 8 <= raw.count,
              stringsOffset + stringsLength <= raw.count,
              weightsOffset <= raw.count
        else { throw LoadError.truncated }

        // Validate every table entry upfront so corrupt string ranges or
        // out-of-bounds vocabulary IDs cannot crash later during lookup.
        func readU16(_ off: Int) -> Int {
            Int(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: off, as: UInt16.self)))
        }
        for i in 0 ..< vocabSize {
            let entryOff = vocabTableOffset + i * 8
            let strOff = readU32(entryOff)
            let strLen = readU16(entryOff + 4)
            guard strOff <= stringsLength, strLen <= stringsLength - strOff else {
                throw LoadError.truncated
            }
        }
        for i in 0 ..< vocabSize {
            let entryOff = foldedIndexOffset + i * 8
            let strOff = readU32(entryOff)
            let strLen = readU16(entryOff + 4)
            let vid = readU16(entryOff + 6)
            guard strOff <= stringsLength, strLen <= stringsLength - strOff else {
                throw LoadError.truncated
            }
            guard vid < vocabSize else {
                throw LoadError.badHeader
            }
        }

        var pos = weightsOffset
        func nextQMat(rows: Int, cols: Int) throws -> QuantMatrix {
            let scalesOff = pos
            pos += rows * 4
            let dataOff = pos
            pos += rows * cols
            pos = (pos + 3) & ~3
            guard pos <= raw.count else { throw LoadError.truncated }
            return QuantMatrix(rows: rows, cols: cols, scalesOffset: scalesOff, dataOffset: dataOff)
        }
        func nextF32(count: Int) throws -> Int {
            let off = pos
            pos += count * 4
            pos = (pos + 3) & ~3
            guard pos <= raw.count else { throw LoadError.truncated }
            return off
        }

        embedMat = try nextQMat(rows: vocabSize, cols: embedDim)
        wihMat = try nextQMat(rows: 3 * hiddenDim, cols: embedDim)
        whhMat = try nextQMat(rows: 3 * hiddenDim, cols: hiddenDim)
        bhOffset = try nextF32(count: 3 * hiddenDim)
        wprojMat = try nextQMat(rows: embedDim, cols: hiddenDim)
        bprojOffset = try nextF32(count: embedDim)
        boutOffset = try nextF32(count: vocabSize)
    }

    // MARK: Vocabulary lookup

    @inline(__always) private func u32(_ off: Int) -> Int {
        Int(UInt32(littleEndian: base.loadUnaligned(fromByteOffset: off, as: UInt32.self)))
    }

    @inline(__always) private func u16(_ off: Int) -> Int {
        Int(UInt16(littleEndian: base.loadUnaligned(fromByteOffset: off, as: UInt16.self)))
    }

    public func word(forID id: Int) -> String {
        guard id >= 0, id < vocabSize else { return "" }
        let entryOff = vocabTableOffset + id * 8
        let strOff = stringsOffset + u32(entryOff)
        let strLen = u16(entryOff + 4)
        return String(decoding: UnsafeRawBufferPointer(rebasing: base[strOff ..< strOff + strLen]), as: UTF8.self)
    }

    /// Binary search in the sorted folded-key index (`O(log V)`, zero allocations).
    public func vocabID(for word: String) -> Int? {
        let folded = LexiconKey.fold(word)
        guard !folded.isEmpty else { return nil }
        return vocabID(forFolded: folded)
    }

    public func vocabID(forFolded folded: [UInt8]) -> Int? {
        var lo = 0
        var hi = vocabSize
        while lo < hi {
            let mid = (lo + hi) >> 1
            let entryOff = foldedIndexOffset + mid * 8
            let strOff = stringsOffset + u32(entryOff)
            let strLen = u16(entryOff + 4)
            let cmp = compareBytes(baseOffset: strOff, length: strLen, to: folded)
            if cmp == 0 {
                return u16(entryOff + 6)
            } else if cmp < 0 {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return nil
    }

    @inline(__always)
    private func compareBytes(baseOffset: Int, length: Int, to target: [UInt8]) -> Int {
        let n = min(length, target.count)
        for i in 0 ..< n {
            let a = base[baseOffset + i]
            let b = target[i]
            if a != b { return a < b ? -1 : 1 }
        }
        if length == target.count { return 0 }
        return length < target.count ? -1 : 1
    }

    // MARK: Inference & caching

    /// Returns a snapshot of the log-probabilities over the vocabulary given
    /// the preceding words in the current sentence (`[]` at sentence start).
    /// Cached per context so mid-word rescoring is O(1).
    public func logProbabilities(after contextWords: [String]) -> [Float] {
        let key = contextWords.suffix(10).map { $0.lowercased() }
        cacheLock.lock()
        if cachedContext == key, !cachedLogProbs.isEmpty {
            let hit = cachedLogProbs
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let computed = evaluate(contextWords: key)

        cacheLock.lock()
        cachedContext = key
        cachedLogProbs = computed
        cachedTopPredictions = []
        cacheLock.unlock()
        return computed
    }

    /// Convenience helper for scoring a single candidate word under a context.
    public func logProbability(of word: String, after contextWords: [String]) -> Float? {
        guard let id = vocabID(for: word), id >= 3 else { return nil }
        let probs = logProbabilities(after: contextWords)
        return probs[id]
    }

    /// Top-K next-word predictions with their natural log-probabilities.
    /// Cached per context so repeated mid-word lookups are O(1).
    public func topPredictions(after contextWords: [String], limit: Int = 8) -> [(word: String, logProb: Float)] {
        guard limit > 0 else { return [] }
        let key = contextWords.suffix(10).map { $0.lowercased() }
        let probs = logProbabilities(after: contextWords)
        let maxK = min(vocabSize - 3, max(limit, 32))

        cacheLock.lock()
        if cachedContext == key, cachedTopPredictions.count >= min(limit, vocabSize - 3) {
            let hit = Array(cachedTopPredictions.prefix(limit))
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        var best: [(id: Int, lp: Float)] = []
        best.reserveCapacity(maxK + 1)
        for id in 3 ..< vocabSize {
            let lp = probs[id]
            if best.count < maxK || lp > best[best.count - 1].lp {
                var idx = best.count
                while idx > 0 && lp > best[idx - 1].lp {
                    idx -= 1
                }
                best.insert((id, lp), at: idx)
                if best.count > maxK { best.removeLast() }
            }
        }
        let resolved = best.map { (word(forID: $0.id), $0.lp) }

        cacheLock.lock()
        if cachedContext == key, resolved.count > cachedTopPredictions.count {
            cachedTopPredictions = resolved
        }
        cacheLock.unlock()
        return Array(resolved.prefix(limit))
    }

    // MARK: CIFG LSTM forward pass

    private func evaluate(contextWords: [String]) -> [Float] {
        let H = hiddenDim
        let E = embedDim
        let V = vocabSize

        var tokens: [Int] = [Self.bosID]
        tokens.reserveCapacity(contextWords.count + 1)
        for w in contextWords {
            tokens.append(vocabID(for: w) ?? Self.unkID)
        }

        var h = [Float](repeating: 0, count: H)
        var c = [Float](repeating: 0, count: H)
        var x = [Float](repeating: 0, count: E)
        var z = [Float](repeating: 0, count: 3 * H)
        var ih = [Float](repeating: 0, count: 3 * H)
        var hh = [Float](repeating: 0, count: 3 * H)
        var tile = [Float](repeating: 0, count: Self.tileRows * max(H, E))

        for tid in tokens {
            loadEmbedding(id: tid, into: &x)
            qmatvec(wihMat, input: x, output: &ih, tile: &tile)
            qmatvec(whhMat, input: h, output: &hh, tile: &tile)
            addBiasAndTwo(biasOffset: bhOffset, a: ih, b: hh, into: &z, count: 3 * H)

            for i in 0 ..< H {
                let f = 1.0 / (1.0 + expf(-z[i]))
                let g = tanhf(z[H + i])
                let o = 1.0 / (1.0 + expf(-z[2 * H + i]))
                let ci = f * c[i] + (1.0 - f) * g
                c[i] = ci
                h[i] = o * tanhf(ci)
            }
        }

        var proj = [Float](repeating: 0, count: E)
        qmatvec(wprojMat, input: h, output: &proj, tile: &tile)
        addBiasInPlace(biasOffset: bprojOffset, vec: &proj, count: E)

        var logits = [Float](repeating: 0, count: V)
        qmatvec(embedMat, input: proj, output: &logits, tile: &tile)
        addBiasInPlace(biasOffset: boutOffset, vec: &logits, count: V)

        logSoftmaxInPlace(&logits)
        // Suppress special control tokens (<unk>, <s>, </s>).
        logits[0] = -.infinity
        logits[1] = -.infinity
        logits[2] = -.infinity
        return logits
    }

    private func loadEmbedding(id: Int, into out: inout [Float]) {
        let E = embedDim
        let scale = loadFloat(embedMat.scalesOffset + id * 4)
        let rowOff = embedMat.dataOffset + id * E
        let qPtr = base.baseAddress!.advanced(by: rowOff).assumingMemoryBound(to: Int8.self)
        #if canImport(Accelerate)
        var s = scale
        out.withUnsafeMutableBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return }
            vDSP_vflt8(qPtr, 1, ptr, 1, vDSP_Length(E))
            vDSP_vsmul(ptr, 1, &s, ptr, 1, vDSP_Length(E))
        }
        #else
        for j in 0 ..< E { out[j] = Float(qPtr[j]) * scale }
        #endif
    }

    /// Quantized matrix-vector product `output = (Q * scales) @ input` using a
    /// small 64-row float tile so weights stay `Int8` in `mmap`.
    private func qmatvec(_ mat: QuantMatrix, input: [Float], output: inout [Float], tile: inout [Float]) {
        let rows = mat.rows
        let cols = mat.cols
        let scalesBase = base.baseAddress!.advanced(by: mat.scalesOffset).assumingMemoryBound(to: Float.self)
        let dataBase = base.baseAddress!.advanced(by: mat.dataOffset).assumingMemoryBound(to: Int8.self)

        #if canImport(Accelerate)
        input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                tile.withUnsafeMutableBufferPointer { tileBuf in
                    var r = 0
                    while r < rows {
                        let chunk = min(Self.tileRows, rows - r)
                        vDSP_vflt8(dataBase.advanced(by: r * cols), 1, tileBuf.baseAddress!, 1, vDSP_Length(chunk * cols))
                        vDSP_mmul(
                            tileBuf.baseAddress!, 1,
                            inBuf.baseAddress!, 1,
                            outBuf.baseAddress!.advanced(by: r), 1,
                            vDSP_Length(chunk), 1, vDSP_Length(cols)
                        )
                        vDSP_vmul(
                            outBuf.baseAddress!.advanced(by: r), 1,
                            scalesBase.advanced(by: r), 1,
                            outBuf.baseAddress!.advanced(by: r), 1,
                            vDSP_Length(chunk)
                        )
                        r += chunk
                    }
                }
            }
        }
        #else
        for r in 0 ..< rows {
            let rowPtr = dataBase.advanced(by: r * cols)
            var sum: Float = 0
            for j in 0 ..< cols { sum += Float(rowPtr[j]) * input[j] }
            output[r] = sum * scalesBase[r]
        }
        #endif
    }

    private func addBiasAndTwo(biasOffset: Int, a: [Float], b: [Float], into out: inout [Float], count: Int) {
        let biasPtr = base.baseAddress!.advanced(by: biasOffset).assumingMemoryBound(to: Float.self)
        #if canImport(Accelerate)
        out.withUnsafeMutableBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return }
            vDSP_vadd(a, 1, b, 1, ptr, 1, vDSP_Length(count))
            vDSP_vadd(ptr, 1, biasPtr, 1, ptr, 1, vDSP_Length(count))
        }
        #else
        for i in 0 ..< count { out[i] = a[i] + b[i] + biasPtr[i] }
        #endif
    }

    private func addBiasInPlace(biasOffset: Int, vec: inout [Float], count: Int) {
        let biasPtr = base.baseAddress!.advanced(by: biasOffset).assumingMemoryBound(to: Float.self)
        #if canImport(Accelerate)
        vec.withUnsafeMutableBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return }
            vDSP_vadd(ptr, 1, biasPtr, 1, ptr, 1, vDSP_Length(count))
        }
        #else
        for i in 0 ..< count { vec[i] += biasPtr[i] }
        #endif
    }

    private func logSoftmaxInPlace(_ logits: inout [Float]) {
        let n = logits.count
        var maxVal: Float = -.infinity
        #if canImport(Accelerate)
        var exps = [Float](repeating: 0, count: n)
        logits.withUnsafeMutableBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return }
            vDSP_maxv(ptr, 1, &maxVal, vDSP_Length(n))
            var negMax = -maxVal
            vDSP_vsadd(ptr, 1, &negMax, ptr, 1, vDSP_Length(n))
            var count = Int32(n)
            vvexpf(&exps, ptr, &count)
            var sumExp: Float = 0
            vDSP_sve(exps, 1, &sumExp, vDSP_Length(n))
            var negLogSum = -logf(sumExp)
            vDSP_vsadd(ptr, 1, &negLogSum, ptr, 1, vDSP_Length(n))
        }
        #else
        for i in 0 ..< n where logits[i] > maxVal { maxVal = logits[i] }
        var sumExp: Float = 0
        for i in 0 ..< n {
            let shifted = logits[i] - maxVal
            logits[i] = shifted
            sumExp += expf(shifted)
        }
        let logSum = logf(sumExp)
        for i in 0 ..< n { logits[i] -= logSum }
        #endif
    }

    @inline(__always)
    private func loadFloat(_ offset: Int) -> Float {
        Float(bitPattern: UInt32(littleEndian: base.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
    }
}
