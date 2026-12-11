import XCTest

/// Typing-accuracy benchmark for comparing keyboards on a real device
/// (Keely vs. Gboard). Every tap lands at a key's center plus a seeded random
/// offset that models finger scatter, so each keyboard receives the exact same
/// touches. Measures word accuracy and character error rate of the final text
/// (autocorrect included) and records the key geometry.
///
/// Run with TEST_RUNNER_KEELY_BENCH=1 on a device; switch the active keyboard
/// in Settings/globe between runs. Skipped otherwise.
final class TypingBenchmarkUITests: XCTestCase {
    struct Condition { let name: String; let sigmaX: Double; let sigmaY: Double; let biasY: Double }

    /// Scatter in points, independent of key size: keyboards expose different
    /// accessibility frames (Gboard reports gap-inclusive hit areas, Keely the
    /// visible key), so size-relative scatter would penalize larger frames.
    /// "realistic" ≈ 1.2 mm spread on a 3x phone, landing slightly low, in line
    /// with published thumb-typing touch studies.
    static let conditions = [
        Condition(name: "realistic", sigmaX: 7, sigmaY: 7, biasY: 3),
    ]

    /// Authored for this benchmark (plus a public-domain pangram).
    static let phrases = [
        "the quick brown fox jumps over the lazy dog",
        "see you at the coffee shop around noon",
        "can you send me the photos from last night",
        "i think we should leave early tomorrow",
        "thanks for helping me move this weekend",
        "what time does the game start tonight",
        "please remember to buy milk and bread",
        "my phone battery is almost dead again",
    ]

    var app: XCUIApplication!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["KEELY_BENCH"] == "1" else {
            throw XCTSkip("Benchmark only runs with KEELY_BENCH=1")
        }
        continueAfterFailure = true
    }

    // MARK: Geometry

    struct Keyboard {
        var name: String
        var keys: [Character: CGRect]
        var space: CGRect
        var returnKey: CGRect?
        var keyWidth: CGFloat { keys["q"].map(\.width) ?? 30 }
    }

    private func launch() throws -> Keyboard {
        app = XCUIApplication()
        app.launchArguments = ["-focusTryIt", "-resetKeyboardData"]
        app.launch()
        // KEELY_BENCH_WANT=Keely|Other switches keyboards with the system globe
        // until the wanted one is active.
        let want = ProcessInfo.processInfo.environment["KEELY_BENCH_WANT"]
        var switches = 0
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if let kb = try readKeyboard() {
                if let want, !kb.name.hasPrefix(want), switches < 6 {
                    let globe = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Next keyboard"]
                    let local = app.buttons["Next keyboard"]
                    let target = local.exists ? local : globe
                    print("BENCHDEBUG switching from \(kb.name) via \(target.exists)")
                    if target.exists { target.tap(); switches += 1; sleep(1); continue }
                }
                return kb
            }
            usleep(300_000)
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "no-keyboard"
        shot.lifetime = .keepAlways
        add(shot)
        var labels: [String] = []
        if let snap = try? app.snapshot() {
            func walk(_ s: XCUIElementSnapshot) {
                if !s.label.isEmpty { labels.append("\(s.elementType.rawValue):\(s.label)@\(Int(s.frame.minY))") }
                s.children.forEach(walk)
            }
            walk(snap)
        }
        print("BENCHDEBUG screen \(app.frame) labels: \(labels.prefix(80))")
        throw XCTSkip("No keyboard with letter keys found")
    }

    /// Finds letter keys by accessibility label. Keyboard extensions report
    /// snapshot frames relative to their own window, so frames are shifted to
    /// screen space using one live element query.
    private func readKeyboard() throws -> Keyboard? {
        let snap = try app.snapshot()
        var candidates: [Character: [CGRect]] = [:]
        var space: CGRect?
        var ret: CGRect?
        var isKeely = false
        func walk(_ s: XCUIElementSnapshot) {
            let label = s.label.trimmingCharacters(in: .whitespaces).lowercased()
            if s.elementType == .key {
                if label.count == 1, let c = label.first, c.isLetter, c.isASCII { candidates[c, default: []].append(s.frame) }
                if label == "space" { space = s.frame }
                if label == "return" { ret = s.frame }
            }
            if s.identifier == "c:q" { isKeely = true }
            s.children.forEach(walk)
        }
        walk(snap)
        guard candidates.count >= 26, let localQ = candidates["q"]?.first else { return nil }
        // Some keyboards expose extra elements with letter labels (previews,
        // hidden layers); keep the one that sits on a letter row.
        let pitch = localQ.height
        var keys: [Character: CGRect] = [:]
        for (c, frames) in candidates {
            let onRow = frames.filter {
                $0.minY >= localQ.minY - 2 && $0.minY <= localQ.minY + 3 * pitch
                    && $0.width < localQ.width * 2.5 && abs($0.height - localQ.height) < 4
            }
            if frames.count > 1 { print("BENCHDEBUG duplicate '\(c)': \(frames) -> \(onRow)") }
            keys[c] = onRow.first ?? frames[0]
        }
        let liveQ = app.descendants(matching: .key).matching(NSPredicate(format: "label ==[c] 'q'")).firstMatch.frame
        let dx = liveQ.minX - localQ.minX, dy = liveQ.minY - localQ.minY
        keys = keys.mapValues { $0.offsetBy(dx: dx, dy: dy) }
        let sp = space.map { $0.offsetBy(dx: dx, dy: dy) } ?? {
            let b = keys["b"]!, c = keys["c"]!, m = keys["m"]!
            let pitch = keys["b"]!.minY - keys["g"]!.minY
            return CGRect(x: c.minX, y: b.minY + pitch, width: m.maxX - c.minX, height: b.height)
        }()
        return Keyboard(name: isKeely ? "Keely" : "Other (Gboard?)", keys: keys, space: sp,
                        returnKey: ret.map { $0.offsetBy(dx: dx, dy: dy) })
    }

    // MARK: Typing

    private struct RNG {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        mutating func gaussian() -> Double {
            let u1 = max(next(), 1e-12), u2 = next()
            return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
        }
    }

    private func tap(_ rect: CGRect, _ c: Condition, _ rng: inout RNG) {
        let dx = rng.gaussian() * c.sigmaX
        let dy = rng.gaussian() * c.sigmaY + c.biasY
        let p = CGVector(dx: Double(rect.midX) + dx, dy: Double(rect.midY) + dy)
        app.coordinate(withNormalizedOffset: .zero).withOffset(p).tap()
    }

    private var fieldText: String {
        (app.descendants(matching: .any)["tryIt"].value as? String) ?? ""
    }

    private static func normalize(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
    }

    private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        var prev = Array(0 ... b.count)
        for i in 1 ... a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in stride(from: 1, through: b.count, by: 1) {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    func testTypingAccuracy() throws {
        var report: [String: Any] = [:]
        var keyboardName = ""
        for condition in Self.conditions {
            var rng = RNG(state: 0xC0FFEE)
            var wordsRight = 0, wordsTotal = 0, charErrors = 0, charsTotal = 0
            var samples: [[String: String]] = []
            // One session per condition: phrases separated by return (relaunch
            // only if the keyboard exposes no return key).
            var kb = try launch()
            keyboardName = kb.name
            if report["geometry"] == nil {
                var geometry = Dictionary(uniqueKeysWithValues: kb.keys.map { (String($0.key), NSCoder.string(for: $0.value)) })
                geometry["space"] = NSCoder.string(for: kb.space)
                report["geometry"] = geometry
            }
            let exact = Condition(name: "", sigmaX: 0, sigmaY: 0, biasY: 0)
            var lines: [String] = []
            for (i, phrase) in Self.phrases.enumerated() {
                // Recover like a person would if a stray tap left the letters
                // page (emoji key, 123...): start the phrase on a fresh field.
                if let fresh = try readKeyboard() { kb = fresh } else { app.terminate(); kb = try launch() }
                for ch in phrase {
                    if ch == " " { tap(kb.space, condition, &rng) } else if let r = kb.keys[ch] { tap(r, condition, &rng) }
                }
                tap(kb.space, exact, &rng) // commit last word
                usleep(300_000)
                lines.append(fieldText.components(separatedBy: "\n").last ?? "")
                if let ret = kb.returnKey, i < Self.phrases.count - 1 {
                    tap(ret, exact, &rng)
                    if let fresh = try readKeyboard() { kb = fresh }
                } else {
                    app.terminate()
                    if i < Self.phrases.count - 1 { kb = try launch() }
                }
            }
            for (phrase, typed) in zip(Self.phrases, lines) {
                let want = Self.normalize(phrase), got = Self.normalize(typed)
                for (i, w) in want.enumerated() where i < got.count && got[i] == w { wordsRight += 1 }
                wordsTotal += want.count
                let a = Array(want.joined(separator: " ")), b = Array(got.joined(separator: " "))
                charErrors += Self.editDistance(a, b)
                charsTotal += a.count
                samples.append(["want": phrase, "got": typed])
            }
            let result: [String: Any] = [
                "wordAccuracy": Double(wordsRight) / Double(max(wordsTotal, 1)),
                "charErrorRate": Double(charErrors) / Double(max(charsTotal, 1)),
                "samples": samples,
            ]
            report[condition.name] = result
            print("BENCH \(keyboardName) \(condition.name): words \(wordsRight)/\(wordsTotal), CER \(String(format: "%.3f", Double(charErrors) / Double(max(charsTotal, 1))))")
        }
        report["keyboard"] = keyboardName
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "bench-\(keyboardName)"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("BENCHJSON " + String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: " "))
    }
}
