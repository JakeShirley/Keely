import XCTest
@testable import TextEngine

/// Shared real lexicon compiled once from the bundled en-US data.
enum TestLexicon {
    static let store = LexiconStore(localeIdentifier: "en_US", resources: LexiconStore.bundledResources()!)
    static let lexicon: Lexicon = try! store.load()
    static let blocklist: Set<String> = store.loadBlocklist()
    static let languageModel: NeuralLanguageModel? = store.loadLanguageModel()

    static func engine(
        personal: PersonalDictionary = PersonalDictionary(fileURL: nil),
        languageModel: NeuralLanguageModel? = nil
    ) -> SuggestionEngine {
        SuggestionEngine(lexicon: lexicon, personal: personal, blocklist: blocklist, languageModel: languageModel)
    }
}

func keys(_ s: String) -> [TypedKey] { s.map { TypedKey(String($0)) } }

final class LexiconTests: XCTestCase {
    func testFoldingDropsCaseApostrophesAndDiacritics() {
        XCTAssertEqual(LexiconKey.fold("Don't"), Array("dont".utf8))
        XCTAssertEqual(LexiconKey.fold("Café"), Array("cafe".utf8))
        XCTAssertEqual(LexiconKey.fold("I\u{2019}m"), Array("im".utf8))
    }

    func testBuildAndQuerySmallLexicon() throws {
        let data = LexiconBuilder.build(
            words: [("hello", 500), ("help", 400), ("he", 900), ("Hello", 10), ("don't", 300)],
            bigrams: [("<s>", "Hi", 10), ("thank", "you", 50)]
        )
        let lex = try Lexicon(data: data as NSData)
        XCTAssertEqual(lex.count, 5)
        XCTAssertTrue(lex.contains(word: "hello"))
        XCTAssertTrue(lex.contains(word: "don't"))
        XCTAssertFalse(lex.contains(word: "hel"))
        let exact = lex.exactMatches(LexiconKey.fold("hello"))
        XCTAssertEqual(exact.count, 2)
        XCTAssertEqual(lex.word(at: exact.lowerBound), "hello", "higher frequency first among equal keys")
        XCTAssertEqual(lex.word(at: lex.exactMatches(Array("dont".utf8)).lowerBound), "don't")
        let prefix = lex.range(forPrefix: Array("hel".utf8))
        XCTAssertEqual(Set(prefix.map { lex.word(at: $0) }), ["hello", "Hello", "help"])
        XCTAssertEqual(lex.bigrams(after: "thank").first?.word, "you")
        XCTAssertEqual(lex.bigrams(after: "<s>").first?.word, "Hi")
        XCTAssertTrue(lex.bigrams(after: "zzz").isEmpty)
    }

    func testRejectsCorruptData() {
        XCTAssertThrowsError(try Lexicon(data: Data([1, 2, 3]) as NSData))
        XCTAssertThrowsError(try Lexicon(data: Data(repeating: 0, count: 64) as NSData))
    }

    func testBundledLexiconIsPrebuilt() throws {
        let lex = TestLexicon.lexicon
        XCTAssertGreaterThan(lex.count, 250_000)
        XCTAssertTrue(lex.contains(word: "the"))
        XCTAssertTrue(lex.contains(word: "I'm"))
        XCTAssertTrue(lex.contains(word: "lol"), "curated chat words are merged in")
        XCTAssertFalse(lex.contains(word: "i"), "not_a_word entries are dropped")
        XCTAssertEqual(lex.bigrams(after: "thank").first?.word, "you")
        XCTAssertTrue(TestLexicon.blocklist.contains("fuck"))
    }
}

final class AutocorrectTests: XCTestCase {
    let engine = TestLexicon.engine()

    func corrected(_ typed: String) -> String? {
        engine.suggestions(for: keys(typed)).autocorrection
    }

    func testCommonTypos() {
        XCTAssertEqual(corrected("teh"), "the")
        XCTAssertEqual(corrected("helo"), "hello")
        XCTAssertEqual(corrected("hrllo"), "hello")
        XCTAssertEqual(corrected("becuase"), "because")
        XCTAssertEqual(corrected("tomorow"), "tomorrow")
        XCTAssertEqual(corrected("thw"), "the")
        // Common spelling (not aim) mistakes.
        XCTAssertEqual(corrected("definately"), "definitely")
        XCTAssertEqual(corrected("recieve"), "receive")
        XCTAssertEqual(corrected("seperate"), "separate")
        XCTAssertEqual(corrected("thier"), "their")
        XCTAssertEqual(corrected("goign"), "going")
        XCTAssertEqual(corrected("wierd"), "weird")
    }

    func testLearnedContextBreaksTieBetweenNeighboringKeys() throws {
        let data = LexiconBuilder.build(words: [("bat", 500), ("cat", 500)])
        let personal = PersonalDictionary(fileURL: nil)
        let engine = SuggestionEngine(lexicon: try Lexicon(data: data as NSData), personal: personal)
        personal.notePair(previous: "pet", next: "CAT")
        XCTAssertEqual(engine.suggestions(for: keys("vat")).autocorrection, "bat")
        XCTAssertEqual(engine.suggestions(for: keys("vat"), previousWord: "Pet").autocorrection, "cat")
        XCTAssertNil(engine.suggestions(for: keys("bat"), previousWord: "pet").autocorrection)
    }

    func testShiftedLearnedPairsKeepDictionaryCasing() throws {
        let data = LexiconBuilder.build(words: [("funny", 500)])
        let personal = PersonalDictionary(fileURL: nil)
        let engine = SuggestionEngine(lexicon: try Lexicon(data: data as NSData), personal: personal)
        personal.notePair(previous: "very", next: "FUNNY")
        XCTAssertEqual(engine.suggestions(for: keys("dhbby"), previousWord: "very").autocorrection, "funny")

        personal.learn("Keely")
        personal.notePair(previous: "try", next: "keely")
        XCTAssertNil(engine.suggestions(for: keys("jwwkt")).autocorrection)
        XCTAssertEqual(engine.suggestions(for: keys("jwwkt"), previousWord: "try").autocorrection, "Keely")
    }

    func testShiftRequiresConsistentMissesAndContext() {
        XCTAssertNotEqual(corrected("dhbby"), "funny")
        XCTAssertEqual(engine.suggestions(for: keys("fiis"), previousWord: "Pretty").autocorrection, "good")
        XCTAssertNotEqual(engine.suggestions(for: keys("fpps"), previousWord: "pretty").autocorrection, "good")
        engine.personal.forget("funny")
        XCTAssertFalse(engine.suggestions(for: keys("dhbby"), previousWord: "pretty").candidates.contains("funny"))
    }

    func testRunTogetherWordsAreSplit() {
        // Missed space.
        XCTAssertEqual(corrected("ofthe"), "of the")
        XCTAssertEqual(corrected("alot"), "a lot")
        XCTAssertEqual(corrected("infact"), "in fact")
        XCTAssertEqual(corrected("dontknow"), "don't know")
        // A bottom-row letter that was really a space-bar tap.
        XCTAssertEqual(corrected("Thisnis"), "This is")
        XCTAssertEqual(corrected("whatnis"), "what is")
        XCTAssertFalse(engine.suggestions(for: keys("inthe")).candidates.contains("I the"))
        // Real single-word typos still win.
        XCTAssertEqual(corrected("somthing"), "something")
        XCTAssertNil(corrected("anyway"))
    }

    func testSpaceHitDependsOnTouchPosition() {
        // Only bottom-row letters border the space bar; a touch on the far edge of the key is not a space.
        var low = keys("thisnis")
        low[4].touch = TouchOffset(dx: 0, dy: 0.45)
        XCTAssertEqual(engine.suggestions(for: low).autocorrection, "this is")
        var high = low
        high[4].touch = TouchOffset(dx: 0, dy: -0.45)
        XCTAssertNotEqual(engine.suggestions(for: high).autocorrection, "this is")
        XCTAssertNotEqual(corrected("thishis"), "this is", "home-row letters are never read as a space")
    }

    func testSplitsAcceptTypedApostrophesAndRespectForgetting() {
        XCTAssertEqual(corrected("don'tknow"), "don't know")
        XCTAssertEqual(corrected("don\u{2019}tknow"), "don't know")
        XCTAssertEqual(corrected("we'llsee"), "we'll see")
        XCTAssertEqual(corrected("itsowner"), "its owner")
        XCTAssertEqual(corrected("imnot"), "I'm not")
        let personal = PersonalDictionary(fileURL: nil)
        personal.forget("This is")
        let e = TestLexicon.engine(personal: personal)
        XCTAssertFalse(e.suggestions(for: keys("thisnis")).candidates.contains("this is"))
        XCTAssertNotEqual(e.suggestions(for: keys("thisnis")).autocorrection, "this is")
    }

    func testApostropheAndCapitalizationFixes() {
        XCTAssertEqual(corrected("dont"), "don't")
        XCTAssertEqual(corrected("im"), "I'm")
        XCTAssertEqual(corrected("i"), "I")
        XCTAssertEqual(corrected("cant"), "can't")
        XCTAssertNil(corrected("cafe"), "cafe is a common spelling in its own right")
    }

    func testValidWordsAreLeftAlone() {
        for word in ["hello", "the", "its", "were", "well", "ill", "help", "can"] {
            XCTAssertNil(corrected(word), word)
        }
    }

    func testCasingIsPreserved() {
        XCTAssertEqual(corrected("Teh"), "The")
        XCTAssertEqual(corrected("TEH"), "THE")
    }

    func testMixedCaseAndNumbersAreNotCorrected() {
        XCTAssertNil(corrected("iPhonr"))
        XCTAssertNil(corrected("abc123"))
    }

    func testTouchOffsetsSteerCorrection() {
        // "cat" typed with the "a" touched far toward "s": the spatial model
        // should prefer words with "s" if the literal is unknown.
        let sloppy = [TypedKey("h"), TypedKey("r", touch: TouchOffset(dx: -0.45, dy: 0.45)), TypedKey("l"), TypedKey("l"), TypedKey("o")]
        XCTAssertEqual(engine.suggestions(for: sloppy).autocorrection, "hello")
    }

    func testCompletionsAppear() {
        let result = engine.suggestions(for: keys("tomor"))
        XCTAssertTrue(result.candidates.contains("tomorrow"), "\(result.candidates)")
    }

    func testOffensiveWordsAreBlockedFromSuggestions() {
        let result = engine.suggestions(for: keys("fuc"))
        XCTAssertFalse(result.candidates.contains { $0.lowercased().hasPrefix("fuck") }, "\(result.candidates)")
        engine.blockOffensive = false
        defer { engine.blockOffensive = true }
        XCTAssertTrue(engine.suggestions(for: keys("fuc")).candidates.contains("fuck"))
    }

    func testPersonalDictionaryPreventsCorrectionAndSuggests() {
        let personal = PersonalDictionary(fileURL: nil)
        personal.learn("Zorbly")
        let e = TestLexicon.engine(personal: personal)
        XCTAssertNil(e.suggestions(for: keys("Zorbly")).autocorrection)
        XCTAssertTrue(e.suggestions(for: keys("Zorb")).candidates.contains("Zorbly"))
    }

    func testPlaceNamesAreKnownAndCapitalized() {
        XCTAssertTrue(engine.isKnown("Snoqualmie"))
        XCTAssertEqual(corrected("snoqualmie"), "Snoqualmie")
        XCTAssertEqual(corrected("puyallup"), "Puyallup")
        XCTAssertTrue(engine.suggestions(for: keys("Snoqual")).candidates.contains("Snoqualmie"))
    }

    func testNearbyPlacesAreBoosted() {
        let e = TestLexicon.engine()
        XCTAssertNotEqual(e.suggestions(for: keys("snoqualmei")).autocorrection, "Snoqualmie")
        e.nearbyPlaces = NearbyPlaces(places: [.init(word: "Snoqualmie", weight: 0.6), .init(word: "Zorbleton", weight: 0.3)])
        XCTAssertEqual(e.suggestions(for: keys("snoqualmei")).autocorrection, "Snoqualmie")
        // Names missing from the lexicon are known, completed and corrected too.
        XCTAssertTrue(e.isKnown("Zorbleton"))
        XCTAssertEqual(e.suggestions(for: keys("zorbleton")).autocorrection, "Zorbleton")
        XCTAssertEqual(e.suggestions(for: keys("Zorbletn")).autocorrection, "Zorbleton")
        XCTAssertTrue(e.suggestions(for: keys("Zorb")).candidates.contains("Zorbleton"))
        // Everyday words still win.
        XCTAssertEqual(e.suggestions(for: keys("teh")).autocorrection, "the")
        e.personal.forget("Zorbleton")
        XCTAssertNil(e.suggestions(for: keys("zorbleton")).autocorrection)
        XCTAssertFalse(e.suggestions(for: keys("Zorb")).candidates.contains("Zorbleton"))
        e.nearbyPlaces = .empty
        XCTAssertFalse(e.isKnown("Zorbleton"))
    }

    func testForgottenWordsAreNotSuggested() {
        let personal = PersonalDictionary(fileURL: nil)
        personal.forget("hello")
        let e = TestLexicon.engine(personal: personal)
        XCTAssertFalse(e.suggestions(for: keys("helo")).candidates.contains("hello"))
    }

    func testNextWordPredictions() {
        XCTAssertEqual(engine.predictions(after: nil, sentenceStart: true).first, "I")
        XCTAssertEqual(engine.predictions(after: "thank", sentenceStart: false).first, "you")
        XCTAssertEqual(engine.predictions(after: "going", sentenceStart: false).first, "to")
        XCTAssertEqual(engine.predictions(after: "let", sentenceStart: false).first, "me")
        // Corpus pairs beyond the hand-written ones.
        XCTAssertTrue(engine.predictions(after: "happy", sentenceStart: false).contains("birthday"))
        XCTAssertTrue(engine.predictions(after: "in", sentenceStart: false).contains("the"))
        XCTAssertEqual(engine.predictions(after: "qwzx", sentenceStart: false).count, 3)
    }

    func testSuggestionLatencyIsInteractive() {
        let words = ["teh", "helo", "becuase", "somthing", "definately", "tomorow", "beautful", "probly"]
        // Worst case for the nearby layer: a full list of names the lexicon lacks.
        var rng = SystemRandomNumberGenerator()
        let engine = TestLexicon.engine()
        engine.nearbyPlaces = NearbyPlaces(places: (0 ..< 500).map { _ in
            .init(word: "Q" + String((0 ..< Int.random(in: 4 ... 10, using: &rng)).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement(using: &rng)! }), weight: 0.5)
        })
        // Wall-clock timing on shared CI runners is noisy, so judge the fastest pass.
        var perCall = Double.infinity
        for _ in 0 ..< 5 {
            let start = Date()
            for w in words { _ = engine.suggestions(for: keys(w)) }
            perCall = min(perCall, Date().timeIntervalSince(start) / Double(words.count))
        }
        // Debug build on the host; release on device is several times faster.
        print("suggestion latency: \(String(format: "%.2f", perCall * 1000)) ms per word")
        #if DEBUG
        // Hosted runners are 2-3x slower than a dev Mac; this catches algorithmic regressions, not jitter.
        XCTAssertLessThan(perCall, 0.25, "suggestions took \(perCall * 1000) ms per word (debug build)")
        #else
        XCTAssertLessThan(perCall, 0.01, "suggestions took \(perCall * 1000) ms per word")
        #endif
    }
}

final class TextContextTests: XCTestCase {
    func testCurrentAndPreviousWord() {
        XCTAssertEqual(TextContext.currentWord("hello wor"), "wor")
        XCTAssertEqual(TextContext.currentWord("hello "), "")
        XCTAssertEqual(TextContext.currentWord("I said 'don"), "don")
        XCTAssertEqual(TextContext.currentWord("it's"), "it's")
        XCTAssertEqual(TextContext.previousWord("thank you"), "thank")
        XCTAssertEqual(TextContext.previousWord("thank "), "thank")
        XCTAssertNil(TextContext.previousWord("Done. "))
        XCTAssertNil(TextContext.previousWord(nil))
    }

    func testSentenceStart() {
        XCTAssertTrue(TextContext.isSentenceStart(nil))
        XCTAssertTrue(TextContext.isSentenceStart(""))
        XCTAssertTrue(TextContext.isSentenceStart("Hi. "))
        XCTAssertTrue(TextContext.isSentenceStart("Really?  "))
        XCTAssertTrue(TextContext.isSentenceStart("line\n"))
        XCTAssertTrue(TextContext.isSentenceStart("He said \"hi.\" "))
        XCTAssertFalse(TextContext.isSentenceStart("Hi."))
        XCTAssertFalse(TextContext.isSentenceStart("e.g "))
        XCTAssertFalse(TextContext.isSentenceStart("hello "))
    }

    func testAutoCapModes() {
        XCTAssertFalse(TextContext.shouldAutoCapitalize(nil, mode: .none))
        XCTAssertTrue(TextContext.shouldAutoCapitalize("abc", mode: .allCharacters))
        XCTAssertTrue(TextContext.shouldAutoCapitalize("john ", mode: .words))
        XCTAssertFalse(TextContext.shouldAutoCapitalize("john", mode: .words))
    }

    func testWordDeletion() {
        XCTAssertEqual(TextContext.wordDeletionLength("hello world"), 5)
        XCTAssertEqual(TextContext.wordDeletionLength("hello world  "), 7)
        XCTAssertEqual(TextContext.wordDeletionLength("wow!!"), 2)
        XCTAssertEqual(TextContext.wordDeletionLength("a\n"), 1)
        XCTAssertEqual(TextContext.deletionLength(words: 2, before: "one two three"), 9)
        XCTAssertEqual(TextContext.deletionLength(words: 9, before: "one two"), 7)
    }

    func testPreviousWordsStopsAtSentenceBoundary() {
        XCTAssertEqual(TextContext.previousWords("I am on my "), ["I", "am", "on", "my"])
        XCTAssertEqual(TextContext.previousWords("I am on my w"), ["I", "am", "on", "my"])
        XCTAssertEqual(TextContext.previousWords("Hello. I am on my "), ["I", "am", "on", "my"])
        XCTAssertEqual(TextContext.previousWords("Line one\nWell, I am "), ["Well", "I", "am"])
        XCTAssertEqual(TextContext.previousWords("Done! "), [])
        XCTAssertEqual(TextContext.previousWords("one two three four ", maxCount: 2), ["three", "four"])
    }
}

final class NeuralLanguageModelTests: XCTestCase {
    func testBundledModelLoadsAndPredictsMultiWordContext() throws {
        let lm = try XCTUnwrap(TestLexicon.languageModel, "en_US.klm should be bundled")
        XCTAssertEqual(lm.vocabSize, 12_000)
        XCTAssertEqual(lm.embedDim, 96)
        XCTAssertEqual(lm.hiddenDim, 512)
        XCTAssertNotNil(lm.vocabID(for: "way"))
        XCTAssertNotNil(lm.vocabID(for: "don't"))

        let preds = lm.topPredictions(after: ["I", "am", "on", "my"], limit: 5).map(\.word)
        XCTAssertEqual(preds.first, "way")

        let engine = TestLexicon.engine(languageModel: lm)
        let nextWords = engine.predictions(after: "my", contextWords: ["I", "am", "on", "my"], sentenceStart: false, limit: 3)
        XCTAssertEqual(nextWords.first, "way")

        // Multi-word context disambiguates a typo ("wsy" -> "way" instead of "say").
        let res = engine.suggestions(for: keys("wsy"), previousWord: "my", contextWords: ["I", "am", "on", "my"])
        XCTAssertEqual(res.autocorrection, "way")
    }

    func testRejectsCorruptModelData() {
        XCTAssertThrowsError(try NeuralLanguageModel(data: Data([1, 2, 3]) as NSData))
        XCTAssertThrowsError(try NeuralLanguageModel(data: Data(repeating: 0, count: 64) as NSData))

        // Valid section sizes, but corrupt vocab string range.
        var badStr = Self.makeTinyKLM1Data()
        let vtOff = 64
        badStr.replaceSubrange(vtOff ..< vtOff + 4, with: withUnsafeBytes(of: UInt32(9999).littleEndian) { Data($0) })
        XCTAssertThrowsError(try NeuralLanguageModel(data: badStr as NSData))

        // Valid section sizes, but out-of-range vocabID in folded index.
        var badID = Self.makeTinyKLM1Data()
        let fiOff = 64 + 5 * 8
        badID.replaceSubrange(fiOff + 6 ..< fiOff + 8, with: withUnsafeBytes(of: UInt16(99).littleEndian) { Data($0) })
        XCTAssertThrowsError(try NeuralLanguageModel(data: badID as NSData))
    }

    func testForwardPassNumericalParity() throws {
        let lm = try NeuralLanguageModel(data: Self.makeTinyKLM1Data() as NSData)
        XCTAssertEqual(lm.vocabSize, 5)
        XCTAssertEqual(lm.embedDim, 2)
        XCTAssertEqual(lm.hiddenDim, 2)

        // Exact reference log-probabilities computed from the same weights in NumPy.
        let lpEmpty = lm.logProbabilities(after: [])
        XCTAssertEqual(lpEmpty[3], -1.468174, accuracy: 1e-4)
        XCTAssertEqual(lpEmpty[4], -1.787227, accuracy: 1e-4)

        let lpHello = lm.logProbabilities(after: ["hello"])
        XCTAssertEqual(lpHello[3], -1.477958, accuracy: 1e-4)
        XCTAssertEqual(lpHello[4], -1.753237, accuracy: 1e-4)

        let lpBoth = lm.logProbabilities(after: ["hello", "world"])
        XCTAssertEqual(lpBoth[3], -1.351963, accuracy: 1e-4)
        XCTAssertEqual(lpBoth[4], -2.102439, accuracy: 1e-4)
    }

    func testNeuralModelPreservesSafeguardsAndContextualCompletions() throws {
        let lm = try XCTUnwrap(TestLexicon.languageModel)
        let personal = PersonalDictionary(fileURL: nil)
        personal.learn("Zylophone")
        let engine = TestLexicon.engine(personal: personal, languageModel: lm)
        engine.nearbyPlaces = NearbyPlaces(places: [.init(word: "Snoqualmie", weight: 0.6), .init(word: "Zorbleton", weight: 0.3)])

        // Contextual prefix completion outside unigram top-4 ("w" after "I am on my" -> "way").
        let comp = engine.suggestions(for: keys("w"), previousWord: "my", contextWords: ["I", "am", "on", "my"])
        XCTAssertTrue(comp.candidates.contains("way"))

        // OOV personal dictionary word remains unpenalized and completes.
        let personalRes = engine.suggestions(for: keys("zylo"), previousWord: "the", contextWords: ["the"])
        XCTAssertTrue(personalRes.candidates.contains("Zylophone"))

        // Nearby place name still completes and capitalizes with neural model enabled.
        let placeRes = engine.suggestions(for: keys("zorbl"), previousWord: "in", contextWords: ["in"])
        XCTAssertTrue(placeRes.candidates.contains("Zorbleton"))
        XCTAssertEqual(engine.suggestions(for: keys("snoqualmie"), previousWord: "in", contextWords: ["in"]).autocorrection, "Snoqualmie")

        // Split-word autocorrection still works with neural model enabled.
        XCTAssertEqual(engine.suggestions(for: keys("ofthe"), previousWord: "end", contextWords: ["at", "the", "end"]).autocorrection, "of the")
    }

    /// Builds a deterministic tiny KLM1 binary (V=5, E=2, H=2) in memory.
    private static func makeTinyKLM1Data() -> Data {
        let vocab = ["<unk>", "<s>", "</s>", "hello", "world"]
        let V = vocab.count, E = 2, H = 2
        var strings = Data()
        var vocabTable = Data()
        var foldedEntries: [(Data, UInt16)] = []

        func appendU32(_ d: inout Data, _ v: UInt32) {
            withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
        }
        func appendU16(_ d: inout Data, _ v: UInt16) {
            withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
        }
        func appendF32(_ d: inout Data, _ v: Float) {
            withUnsafeBytes(of: v.bitPattern.littleEndian) { d.append(contentsOf: $0) }
        }
        func align4(_ d: inout Data) {
            while d.count % 4 != 0 { d.append(0) }
        }

        for (i, w) in vocab.enumerated() {
            let bytes = Data(w.utf8)
            appendU32(&vocabTable, UInt32(strings.count))
            appendU16(&vocabTable, UInt16(bytes.count))
            appendU16(&vocabTable, 0)
            strings.append(bytes)
            let fk = i >= 3 ? Data(LexiconKey.fold(w)) : bytes
            foldedEntries.append((fk, UInt16(i)))
        }
        foldedEntries.sort { $0.0.lexicographicallyPrecedes($1.0) }
        var foldedIndex = Data()
        for (fk, vid) in foldedEntries {
            appendU32(&foldedIndex, UInt32(strings.count))
            appendU16(&foldedIndex, UInt16(fk.count))
            appendU16(&foldedIndex, vid)
            strings.append(fk)
        }

        var buf = Data(repeating: 0, count: 64)
        let vtOff = buf.count; buf.append(vocabTable); align4(&buf)
        let fiOff = buf.count; buf.append(foldedIndex); align4(&buf)
        let strOff = buf.count; buf.append(strings); let strLen = strings.count
        while buf.count % 16 != 0 { buf.append(0) }
        let wOff = buf.count

        func appendQMat(_ rows: [[Int8]], scale: Float = 0.01) {
            for _ in rows { appendF32(&buf, scale) }
            for row in rows { for v in row { buf.append(UInt8(bitPattern: v)) } }
            align4(&buf)
        }
        func appendVec(_ vals: [Float]) {
            for v in vals { appendF32(&buf, v) }
            align4(&buf)
        }

        appendQMat([[0, 0], [50, -25], [-20, 40], [80, 30], [-60, 70]])
        appendQMat([[40, -30], [20, 50], [-50, 60], [70, -40], [30, 20], [-40, 80]])
        appendQMat([[25, -15], [10, 35], [-30, 45], [55, -20], [15, 25], [-35, 60]])
        appendVec([0.2, -0.1, 0.05, -0.05, 0.1, 0.3])
        appendQMat([[60, -40], [-30, 80]])
        appendVec([0.1, -0.2])
        appendVec([0.0, 0.0, 0.0, 0.15, -0.1])

        var header = Data()
        for v in [0x314D4C4B as UInt32, 1, UInt32(V), UInt32(E), UInt32(H),
                  UInt32(vtOff), UInt32(fiOff), UInt32(strOff), UInt32(strLen), UInt32(wOff)] {
            appendU32(&header, v)
        }
        header.append(Data(repeating: 0, count: 24))
        buf.replaceSubrange(0 ..< 64, with: header)
        return buf
    }
}

final class PersonalDictionaryTests: XCTestCase {
    func testLearnsAfterThresholdAndPersists() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pd-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let pd = PersonalDictionary(fileURL: url)
        pd.noteUnknownWordCommitted("Kubernetes")
        XCTAssertFalse(pd.contains("Kubernetes"))
        pd.noteUnknownWordCommitted("Kubernetes")
        XCTAssertTrue(pd.contains("Kubernetes"))
        pd.notePair(previous: "deploy", next: "Kubernetes")
        pd.save()
        let reloaded = PersonalDictionary(fileURL: url)
        XCTAssertTrue(reloaded.contains("Kubernetes"))
        XCTAssertEqual(reloaded.pairs(after: "Deploy").first?.word, "Kubernetes")
        reloaded.clear()
        XCTAssertFalse(PersonalDictionary(fileURL: url).contains("Kubernetes"))
    }

    func testForgetBlocksRelearning() {
        let pd = PersonalDictionary(fileURL: nil)
        pd.learn("blorp")
        pd.forget("blorp")
        pd.noteUnknownWordCommitted("blorp")
        pd.noteUnknownWordCommitted("blorp")
        XCTAssertFalse(pd.contains("blorp"))
        pd.learn("blorp") // explicit learn (undo autocorrect) wins
        XCTAssertTrue(pd.contains("blorp"))
    }
}
