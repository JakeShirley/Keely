import Foundation

/// Output of `SuggestionEngine` for the word being typed.
public struct SuggestionResult: Equatable, Sendable {
    /// The literal typed word.
    public var typed: String
    /// Whether `typed` is a known word (lexicon or personal dictionary).
    public var isTypedKnown: Bool
    /// The replacement to apply on the next delimiter, already cased. `nil` = keep the typed word.
    public var autocorrection: String?
    /// Ranked alternatives (cased, deduplicated, never equal to `typed`).
    public var candidates: [String]

    public init(typed: String, isTypedKnown: Bool, autocorrection: String?, candidates: [String]) {
        self.typed = typed; self.isTypedKnown = isTypedKnown; self.autocorrection = autocorrection; self.candidates = candidates
    }

    public static let empty = SuggestionResult(typed: "", isTypedKnown: false, autocorrection: nil, candidates: [])
}

/// Spatial + frequency autocorrect and prediction.
///
/// Corrections come from a weighted Damerau-Levenshtein search over the
/// lexicon's implicit trie. Substitution cost is the squared distance between
/// the actual touch point and the candidate key's center, so a sloppy tap
/// between "e" and "r" is cheap to reinterpret, but a far-away key is not.
/// Corrections get a bounded bonus for following the previous word.
public final class SuggestionEngine {
    public struct Tuning: Sendable {
        public var insertCost = 1.6        // typed an extra character
        public var deleteCost = 1.6        // missed a character
        public var transposeCost = 1.2
        /// Missing or extra repeat of the same letter ("helo" / "helllo").
        public var doubledLetterCost = 0.7
        public var maxSubstitutionCost = 2.6
        public var spatialWeight = 1.0
        public var costWeight = 1.5
        public var completionPenaltyPerChar = 0.08
        /// Calibrated for the corpus-based frequency scale (ln(freq) ~1-10).
        public var minAutocorrectScore = 2.0
        /// Vowel-for-vowel mistakes are usually spelling, not aim ("seperate").
        public var vowelSubstitutionCost = 1.3
        /// Two words typed without a space ("ofthe" -> "of the").
        public var missedSpaceCost = 1.4
        /// Added to the spatial cost of reading a letter as a sloppy space-bar tap ("thisnis" -> "this is").
        public var spaceHitPenalty = 0.4
        /// Letters farther than this (squared key pitches) from the space bar are never read as a space.
        public var maxSpaceHitDistance = 1.6
        /// The two halves of a split are a known word pair.
        public var splitBigramBonus = 2.0
        /// Each half of a split must be at least this common, so junk words never split off.
        public var minSplitPartFrequency = 100
        /// Weight applied to positive neural LM log-probability above `neuralBaselineLogProb`.
        public var neuralContextWeight = 0.35
        /// Log-probability floor below which the neural LM adds 0 bonus (keeps OOV words unpenalized).
        public var neuralBaselineLogProb = 9.0
        /// Upper bound on the neural LM score bonus so context never overrides a far-away key.
        public var maxNeuralBonus = 3.0
        public init() {}
        func searchBudget(_ n: Int) -> Double { min(1.2 + 0.5 * Double(n), 4.5) }
        func autocorrectBudget(_ n: Int) -> Double { n <= 2 ? 1.05 : min(0.8 + 0.5 * Double(n), 3.4) }
    }

    public let lexicon: Lexicon
    public let personal: PersonalDictionary
    public let languageModel: NeuralLanguageModel?
    public var geometry: KeyGeometry
    public var tuning = Tuning()
    public var blocklist: Set<String>
    public var blockOffensive = true
    /// Place names near the user (opt-in, written by the app), boosted so
    /// they complete and autocorrect like everyday words.
    public var nearbyPlaces = NearbyPlaces.empty {
        didSet {
            guard nearbyPlaces != oldValue else { return }
            nearby = NearbyWords(nearbyPlaces, lexicon: lexicon)
        }
    }
    private var nearby = NearbyWords.empty

    public init(
        lexicon: Lexicon,
        personal: PersonalDictionary,
        blocklist: Set<String> = [],
        geometry: KeyGeometry = .qwerty,
        languageModel: NeuralLanguageModel? = nil
    ) {
        self.lexicon = lexicon
        self.personal = personal
        self.blocklist = blocklist
        self.geometry = geometry
        self.languageModel = languageModel
    }

    // MARK: Public API

    public func isKnown(_ word: String) -> Bool {
        if personal.contains(word) { return true }
        let lower = word.lowercased()
        if nearby.entry(lowercased: lower) != nil { return true }
        return lexicon.exactMatches(LexiconKey.fold(word)).contains { lexicon.word(at: $0).lowercased() == lower }
    }

    public func suggestions(
        for keys: [TypedKey],
        previousWord: String? = nil,
        contextWords: [String] = [],
        autocorrect: Bool = true,
        limit: Int = 6
    ) -> SuggestionResult {
        let typed = keys.map(\.text).joined()
        guard !typed.isEmpty else { return .empty }
        let input = foldedInput(keys)
        let known = isKnown(typed)
        guard !input.bytes.isEmpty else {
            return SuggestionResult(typed: typed, isTypedKnown: known, autocorrection: nil, candidates: [])
        }

        let effectivePrev = previousWord ?? contextWords.last
        let effectiveContext: [String]
        if !contextWords.isEmpty {
            effectiveContext = contextWords
        } else if let previousWord {
            effectiveContext = [previousWord]
        } else {
            effectiveContext = []
        }

        // Cached per context inside NeuralLanguageModel: O(1) on every mid-word keystroke.
        let lmLogProbs: [Float]? = languageModel?.logProbabilities(after: effectiveContext)

        var context: [String: Double] = [:]
        if !known {
            for (word, weight) in pairWeights(after: effectivePrev, sentenceStart: false) {
                context[word.lowercased(), default: 0] += weight
            }
        }
        var scored: [String: Scored] = [:]
        func consider(_ word: String, freq: Int, cost: Double, completion: Bool) {
            if personal.isForgotten(word) { return }
            if isBlocked(word), word.lowercased() != typed.lowercased() { return }
            var freq = freq
            if !nearby.isEmpty, let place = nearby.entry(lowercased: word.lowercased()) { freq = max(freq, place.freq) }
            var score = log(Double(max(1, freq))) - tuning.costWeight * cost
            if !completion, !context.isEmpty, let weight = context[word.lowercased()] { score += min(2, weight / 30) }
            if let lmLogProbs, let lm = languageModel, let vid = lm.vocabID(for: word), vid >= 3 {
                let rawBonus = (Double(lmLogProbs[vid]) + tuning.neuralBaselineLogProb) * tuning.neuralContextWeight
                if rawBonus > 0 {
                    score += min(tuning.maxNeuralBonus, rawBonus)
                }
            }
            if completion { score -= tuning.completionPenaltyPerChar * Double(max(0, word.count - typed.count)) }
            if let existing = scored[word], existing.score >= score { return }
            scored[word] = Scored(score: score, cost: cost, completion: completion)
        }

        let search = searchLexicon(input)
        for (entry, cost) in search.corrections {
            consider(lexicon.word(at: entry), freq: lexicon.frequency(at: entry), cost: cost, completion: false)
        }
        for (range, cost) in search.completionRanges {
            for entry in lexicon.topEntries(in: range, limit: 4) where lexicon.keyLength(entry) > input.bytes.count {
                consider(lexicon.word(at: entry), freq: lexicon.frequency(at: entry), cost: cost, completion: true)
            }
        }
        if let lm = languageModel {
            // The lexicon's unigram top-4 completion shortlist can exclude a
            // contextually likely word (e.g. "I am on my w" -> "way").
            for (word, _) in lm.topPredictions(after: effectiveContext, limit: 32) {
                let key = LexiconKey.fold(word)
                guard key.count > input.bytes.count, key.starts(with: input.bytes) else { continue }
                let matches = lexicon.exactMatches(key)
                if let first = matches.first {
                    let freq = matches.first(where: { lexicon.word(at: $0).lowercased() == word.lowercased() })
                        .map { lexicon.frequency(at: $0) } ?? lexicon.frequency(at: first)
                    consider(word, freq: freq, cost: 0, completion: true)
                }
            }
        }
        if !nearby.isEmpty {
            // The lexicon's top-4 completions can miss a small nearby place,
            // and places missing from the lexicon need their own edit check.
            for place in nearby.withPrefix(input.bytes) where place.key.count > input.bytes.count {
                consider(place.word, freq: place.freq, cost: 0, completion: true)
            }
            for place in nearby.entries where !place.inLexicon {
                if let cost = editCost(input, place.key, budget: tuning.searchBudget(input.bytes.count)) {
                    consider(place.word, freq: place.freq, cost: cost, completion: false)
                }
            }
        }
        for (word, count) in personal.words {
            let key = LexiconKey.fold(word)
            let freq = 20000 + 5000 * min(count, 8)
            if key.count > input.bytes.count, key.starts(with: input.bytes) {
                consider(word, freq: freq, cost: 0, completion: true)
            } else if let cost = editCost(input, key, budget: tuning.searchBudget(input.bytes.count)) {
                consider(word, freq: freq, cost: cost, completion: false)
            }
            if !context.isEmpty, let weight = context[word.lowercased()], weight >= 20, let cost = shiftedCost(input, key) {
                consider(word, freq: freq, cost: cost, completion: false)
            }
        }

        if !known {
            // A shared offset can put the entire word outside the trie search budget.
            // Check only likely continuations, never every word in the dictionary.
            for (word, weight) in context where weight >= 20 {
                let key = LexiconKey.fold(word)
                guard let cost = shiftedCost(input, key) else { continue }
                for entry in lexicon.exactMatches(key) {
                    let candidate = lexicon.word(at: entry)
                    if candidate.lowercased() == word {
                        consider(candidate, freq: lexicon.frequency(at: entry), cost: cost, completion: false)
                    }
                }
            }
            for split in splitCandidates(input, typed: typed) where (scored[split.phrase]?.score ?? -.infinity) < split.score {
                scored[split.phrase] = Scored(score: split.score, cost: split.cost, completion: false)
            }
        }

        let ranked = scored.sorted { $0.value.score != $1.value.score ? $0.value.score > $1.value.score : $0.key < $1.key }

        var autocorrection: String?
        if autocorrect {
            autocorrection = chooseAutocorrection(typed: typed, known: known, ranked: ranked, inputLength: input.bytes.count)
        }

        var seen = Set<String>([typed])
        var candidates: [String] = []
        if let autocorrection { seen.insert(autocorrection); candidates.append(autocorrection) }
        for (word, _) in ranked {
            let cased = Casing.apply(from: typed, to: word)
            if seen.insert(cased).inserted { candidates.append(cased) }
            if candidates.count >= limit { break }
        }
        return SuggestionResult(typed: typed, isTypedKnown: known, autocorrection: autocorrection, candidates: candidates)
    }

    private func pairWeights(after previousWord: String?, sentenceStart: Bool) -> [String: Double] {
        var weights: [String: Double] = [:]
        let prevKey = sentenceStart ? "<s>" : previousWord.map { String(decoding: LexiconKey.fold($0), as: UTF8.self) }
        if let prevKey {
            for (w, weight) in lexicon.bigrams(after: prevKey) { weights[w, default: 0] += Double(weight) }
            if !sentenceStart, let previousWord {
                for (w, count) in personal.pairs(after: previousWord) { weights[w, default: 0] += Double(count) * 25 }
            }
        }
        return weights
    }

    /// Next-word predictions when no word is being composed.
    public func predictions(after previousWord: String?, contextWords: [String] = [], sentenceStart: Bool, limit: Int = 3) -> [String] {
        let effectivePrev = previousWord ?? contextWords.last
        var weights: [String: Double] = [:]

        if let lm = languageModel {
            let effectiveContext: [String]
            if sentenceStart {
                effectiveContext = []
            } else if !contextWords.isEmpty {
                effectiveContext = contextWords
            } else if let effectivePrev {
                effectiveContext = [effectivePrev]
            } else {
                effectiveContext = []
            }

            // Multi-word neural predictions lead the ranking.
            for (word, lp) in lm.topPredictions(after: effectiveContext, limit: max(limit * 4, 12)) {
                weights[word, default: 0] += exp(Double(lp)) * 100.0
            }
            // Blend curated/corpus bigrams lightly so chat shortcuts stay responsive.
            let prevKey = sentenceStart ? "<s>" : effectivePrev.map { String(decoding: LexiconKey.fold($0), as: UTF8.self) }
            if let prevKey {
                for (w, weight) in lexicon.bigrams(after: prevKey) {
                    weights[w, default: 0] += Double(weight) * 0.25
                }
            }
            // User's own learned pairs stay strongest.
            if !sentenceStart, let effectivePrev {
                for (w, count) in personal.pairs(after: effectivePrev) {
                    weights[w, default: 0] += Double(count) * 25.0
                }
            }
        } else {
            weights = pairWeights(after: effectivePrev, sentenceStart: sentenceStart)
        }

        if weights.isEmpty {
            let fallback = sentenceStart ? ["I", "The", "I'm"] : ["the", "I", "and"]
            for (i, w) in fallback.enumerated() { weights[w] = Double(3 - i) }
        }
        var out: [String] = []
        for (w, _) in weights.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) {
            if personal.isForgotten(w) || isBlocked(w) { continue }
            let cased = sentenceStart ? Casing.capitalizeFirst(w) : w
            if !out.contains(cased) { out.append(cased) }
            if out.count == limit { break }
        }
        return out
    }

    /// Blocklisted words and their simple inflections ("fucks", "shitty").
    public func isBlocked(_ word: String) -> Bool {
        guard blockOffensive, !blocklist.isEmpty else { return false }
        let w = word.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if blocklist.contains(w) { return true }
        for suffix in ["'s", "s", "es", "ed", "ing", "er", "ers", "y", "ty"] where w.hasSuffix(suffix) {
            if blocklist.contains(String(w.dropLast(suffix.count))) { return true }
        }
        return false
    }

    // MARK: Autocorrect policy

    struct Scored {
        var score: Double
        var cost: Double
        var completion: Bool
    }

    private func chooseAutocorrection(typed: String, known: Bool, ranked: [(key: String, value: Scored)], inputLength: Int) -> String? {
        if typed.contains(where: { $0.isNumber }) { return nil }
        // Mixed case like "iPhone" or "McDonald" signals intent; leave it.
        let tail = typed.dropFirst()
        if tail.contains(where: \.isUppercase), tail.contains(where: \.isLowercase) { return nil }

        if known {
            guard typed == typed.lowercased(), !personal.contains(typed) else { return nil }
            let entries = lexicon.exactMatches(LexiconKey.fold(typed))
            // Capitalization fix, e.g. "i" -> "I", "monday" -> "Monday".
            let sameLetters = entries.map { lexicon.word(at: $0) }.filter { $0.lowercased() == typed }
            if !sameLetters.isEmpty, !sameLetters.contains(typed), let fixed = sameLetters.first {
                return fixed
            }
            if sameLetters.isEmpty, let place = nearby.entry(lowercased: typed), place.word != typed, !personal.isForgotten(place.word) {
                return place.word
            }
            // Contraction fix only when the apostrophe-less form is rare by comparison ("cant" -> "can't"), never between two real words ("its" / "it's").
            let typedFreq = entries.filter { lexicon.word(at: $0) == typed }.map { lexicon.frequency(at: $0) }.max() ?? 0
            if let top = entries.first, lexicon.word(at: top).contains("'"), !isBlocked(lexicon.word(at: top)),
               lexicon.frequency(at: top) >= 50 * max(typedFreq, 1) {
                return lexicon.word(at: top)
            }
            return nil
        }

        guard let best = ranked.first(where: { !$0.value.completion }) else { return nil }
        let budget = tuning.autocorrectBudget(inputLength)
        guard best.value.cost <= budget, best.value.score >= tuning.minAutocorrectScore || best.value.cost == 0 else { return nil }
        if inputLength == 1 && best.value.cost > 0 { return nil }
        return Casing.apply(from: typed, to: best.key)
    }

    // MARK: Search

    struct Input {
        var bytes: [UInt8]
        var touches: [TouchOffset?]
    }

    func foldedInput(_ keys: [TypedKey]) -> Input {
        var bytes: [UInt8] = []
        var touches: [TouchOffset?] = []
        for key in keys {
            let folded = LexiconKey.fold(key.text)
            for b in folded {
                bytes.append(b)
                touches.append(folded.count == 1 ? key.touch : nil)
            }
        }
        return Input(bytes: bytes, touches: touches)
    }

    @inline(__always)
    func substitutionCost(_ candidate: UInt8, _ input: Input, _ j: Int) -> Double {
        let typed = input.bytes[j]
        guard let tc = geometry.center(of: typed), let cc = geometry.center(of: candidate) else {
            return candidate == typed ? 0 : tuning.maxSubstitutionCost
        }
        let t = input.touches[j] ?? .zero
        let dx = tc.x + t.dx - cc.x
        let dy = tc.y + t.dy - cc.y
        let raw = (dx * dx + dy * dy) * tuning.spatialWeight
        // Hitting the intended key's own area is always cheap.
        if candidate == typed { return min(raw, 0.25) }
        if Self.isVowel(candidate), Self.isVowel(typed) { return min(raw, tuning.vowelSubstitutionCost) }
        return min(raw, tuning.maxSubstitutionCost)
    }

    @inline(__always)
    static func isVowel(_ b: UInt8) -> Bool {
        b == 0x61 || b == 0x65 || b == 0x69 || b == 0x6F || b == 0x75 // a e i o u
    }

    /// Fit one common displacement to neighboring-key misses. Charge once for
    /// the shift, then for how far each miss deviates from that shift.
    private func shiftedCost(_ input: Input, _ word: [UInt8]) -> Double? {
        guard word.count >= 4, word.count == input.bytes.count else { return nil }
        var dx = 0.0, dy = 0.0, squared = 0.0, misses = 0.0, matchedCost = 0.0
        for i in word.indices {
            if word[i] == input.bytes[i] {
                matchedCost += substitutionCost(word[i], input, i)
                continue
            }
            guard let typed = geometry.center(of: input.bytes[i]), let target = geometry.center(of: word[i]) else { return nil }
            let touch = input.touches[i] ?? .zero
            let x = typed.x + touch.dx - target.x, y = typed.y + touch.dy - target.y
            guard x * x + y * y <= 2.25 else { return nil }
            dx += x
            dy += y
            squared += x * x + y * y
            misses += 1
        }
        guard misses >= 3 else { return nil }
        let explained = (dx * dx + dy * dy) / misses
        guard explained >= squared * 0.5 else { return nil }
        return matchedCost + (1 + squared - explained) * tuning.spatialWeight
    }

    struct SearchResult {
        var corrections: [(Int, Double)] = []
        var completionRanges: [(Range<Int>, Double)] = []
    }

    func searchLexicon(_ input: Input) -> SearchResult {
        let n = input.bytes.count
        let width = n + 1
        let maxDepth = n + 2
        let budget = tuning.searchBudget(n)
        let completionBudget = min(budget, 1.6)
        var rows = [Double](repeating: 0, count: width * (maxDepth + 1))
        for j in 0 ... n { rows[j] = Double(j) * tuning.insertCost }
        var path = [UInt8](repeating: 0, count: maxDepth + 1)
        var result = SearchResult()

        func visit(_ range: Range<Int>, _ depth: Int) {
            let rowBase = depth * width
            if depth > 0 {
                let finalCost = rows[rowBase + n]
                if finalCost <= budget {
                    for i in lexicon.terminals(in: range, depth: depth) { result.corrections.append((i, finalCost)) }
                }
                if depth == n, finalCost <= completionBudget { result.completionRanges.append((range, finalCost)) }
            }
            if depth >= maxDepth { return }
            lexicon.forEachChild(of: range, depth: depth) { byte, child in
                let next = rowBase + width
                rows[next] = rows[rowBase] + tuning.deleteCost
                var minValue = rows[next]
                if n > 0 {
                    for j in 1 ... n {
                        var v = rows[rowBase + j - 1] + substitutionCost(byte, input, j - 1)
                        let del = depth >= 1 && path[depth - 1] == byte ? tuning.doubledLetterCost : tuning.deleteCost
                        let ins = j >= 2 && input.bytes[j - 1] == input.bytes[j - 2] ? tuning.doubledLetterCost : tuning.insertCost
                        v = min(v, rows[rowBase + j] + del)
                        v = min(v, rows[next + j - 1] + ins)
                        if depth >= 1, j >= 2, byte == input.bytes[j - 2], path[depth - 1] == input.bytes[j - 1] {
                            v = min(v, rows[rowBase - width + j - 2] + tuning.transposeCost)
                        }
                        rows[next + j] = v
                        if v < minValue { minValue = v }
                    }
                }
                guard minValue <= budget else { return }
                path[depth] = byte
                visit(child, depth + 1)
            }
        }
        visit(0 ..< lexicon.count, 0)
        return result
    }

    // MARK: Split words

    struct Split {
        var phrase: String
        var score: Double
        var cost: Double
    }

    /// Two-word readings of an unknown word: a missed space ("ofthe") or a
    /// bottom-row letter that was really a sloppy space-bar tap ("thisnis").
    /// Scored like a single word using the rarer half, so a split only wins
    /// when both halves are everyday words.
    func splitCandidates(_ input: Input, typed: String) -> [Split] {
        let bytes = input.bytes
        let n = bytes.count
        // Apostrophes fold away, so "don'tknow" splits like "dontknow".
        // Letter indexes typed right after an apostrophe, so "we'llsee" keeps "we'll".
        var apostropheBefore = Set<Int>()
        var letterCount = 0
        for scalar in typed.unicodeScalars {
            if scalar == "'" || scalar == "\u{2019}" || scalar == "\u{2018}" {
                apostropheBefore.insert(letterCount)
            } else {
                guard scalar.isASCII, scalar.properties.isAlphabetic else { return [] }
                letterCount += 1
            }
        }
        guard n >= 3, letterCount == n else { return [] }
        func typedApostrophe(_ r: Range<Int>) -> Bool { r.count > 1 && apostropheBefore.contains { $0 > r.lowerBound && $0 < r.upperBound } }
        var out: [Split] = []
        func add(_ left: ArraySlice<UInt8>, _ right: ArraySlice<UInt8>, cost: Double) {
            guard let a = splitPart(left, typedApostrophe: typedApostrophe(left.indices)),
                  let b = splitPart(right, typedApostrophe: typedApostrophe(right.indices)) else { return }
            var score = min(log(Double(a.freq)), log(Double(b.freq))) - tuning.costWeight * cost
            let rightKey = Array(right)
            if lexicon.bigrams(after: String(decoding: left, as: UTF8.self)).contains(where: { LexiconKey.fold($0.word) == rightKey }) {
                score += tuning.splitBigramBonus
            }
            let phrase = a.word + " " + b.word
            if personal.isForgotten(phrase) { return }
            out.append(Split(phrase: phrase, score: score, cost: cost))
        }
        for k in 1 ..< n {
            add(bytes[..<k], bytes[k...], cost: tuning.missedSpaceCost)
        }
        // One-letter halves only come from a missed space: "inthe" is "in the", not "I the".
        if n >= 5 {
            for k in 2 ... n - 3 {
                guard let d = geometry.squaredDistanceToSpace(from: bytes[k], touch: input.touches[k] ?? .zero),
                      d <= tuning.maxSpaceHitDistance else { continue }
                add(bytes[..<k], bytes[(k + 1)...], cost: d * tuning.spatialWeight + tuning.spaceHitPenalty)
            }
        }
        return out
    }

    /// The usable word for one half of a split. A typed apostrophe picks the
    /// contraction; otherwise a plain word wins unless its contraction is far
    /// more common, matching the single-word rule ("its" stays, "dont" -> "don't").
    private func splitPart(_ key: ArraySlice<UInt8>, typedApostrophe: Bool) -> (word: String, freq: Int)? {
        // "a" and "I" are the only one-letter words worth splitting off.
        if key.count == 1, key.first != 0x61, key.first != 0x69 { return nil }
        var plain: (word: String, freq: Int)?
        var contraction: (word: String, freq: Int)?
        for i in lexicon.exactMatches(Array(key)) {
            let freq = lexicon.frequency(at: i)
            if freq < tuning.minSplitPartFrequency { break }
            let word = lexicon.word(at: i)
            if personal.isForgotten(word) || isBlocked(word) { continue }
            if word.contains("'") {
                if contraction == nil { contraction = (word, freq) }
            } else if plain == nil {
                plain = (word, freq)
            }
        }
        if typedApostrophe { return contraction ?? plain }
        guard let plain else { return contraction }
        if let contraction, contraction.freq >= 50 * plain.freq { return contraction }
        return plain
    }

    /// Weighted edit distance between typed input and one folded word, or nil if over budget.
    func editCost(_ input: Input, _ word: [UInt8], budget: Double) -> Double? {
        let n = input.bytes.count, m = word.count
        if abs(n - m) > 2 { return nil }
        var prev2 = [Double](repeating: 0, count: n + 1)
        var prev = (0 ... n).map { Double($0) * tuning.insertCost }
        var cur = prev
        guard m > 0 else { return nil }
        for i in 1 ... m {
            cur[0] = prev[0] + tuning.deleteCost
            for j in stride(from: 1, through: n, by: 1) {
                var v = prev[j - 1] + substitutionCost(word[i - 1], input, j - 1)
                let del = i >= 2 && word[i - 1] == word[i - 2] ? tuning.doubledLetterCost : tuning.deleteCost
                let ins = j >= 2 && input.bytes[j - 1] == input.bytes[j - 2] ? tuning.doubledLetterCost : tuning.insertCost
                v = min(v, prev[j] + del, cur[j - 1] + ins)
                if i >= 2, j >= 2, word[i - 1] == input.bytes[j - 2], word[i - 2] == input.bytes[j - 1] {
                    v = min(v, prev2[j - 2] + tuning.transposeCost)
                }
                cur[j] = v
            }
            prev2 = prev; prev = cur
        }
        let c = prev[n]
        return c <= budget ? c : nil
    }
}

/// Case transfer from what the user typed to a suggestion.
public enum Casing {
    public static func apply(from typed: String, to word: String) -> String {
        let letters = typed.filter(\.isLetter)
        if letters.count > 1, letters == letters.uppercased(), letters != letters.lowercased() {
            return word.uppercased()
        }
        if let first = typed.first, first.isUppercase { return capitalizeFirst(word) }
        return word
    }

    public static func capitalizeFirst(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }
}
