import KeyboardCore
import TextEngine
import XCTest

/// Measures how long one keystroke blocks the main thread (InputController:
/// text edit + autocorrect/suggestion refresh). Meant to run on a device.
final class KeystrokeLatencyTests: XCTestCase {
    func testKeystrokeLatency() throws {
        let store = LexiconStore(localeIdentifier: "en_US", resources: try XCTUnwrap(LexiconStore.bundledResources()))
        let personal = PersonalDictionary(fileURL: nil)
        let doc = InMemoryTextDocument()
        let controller = InputController(document: doc, personal: personal)
        controller.engine = SuggestionEngine(
            lexicon: try store.load(),
            personal: personal,
            blocklist: store.loadBlocklist(),
            languageModel: store.loadLanguageModel()
        )
        let text = "the quick brown fox jumps over the lazy dog see you at the coffee shop around noon can you send me the photos from last night "
        var samples: [Double] = []
        for _ in 0 ..< 3 {
            doc.reset()
            controller.textDidChange()
            for ch in text {
                let t0 = DispatchTime.now().uptimeNanoseconds
                if ch == " " { controller.space() } else { controller.insertCharacter(String(ch)) }
                samples.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
            }
        }
        samples.sort()
        let mean = samples.reduce(0, +) / Double(samples.count)
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        #if DEBUG
        let config = "Debug"
        #else
        let config = "Release"
        #endif
        print(String(format: "LATENCY %@ mean %.1f ms, p95 %.1f ms, max %.1f ms (%d keys)", config, mean, p95, samples.last!, samples.count))
    }
}
