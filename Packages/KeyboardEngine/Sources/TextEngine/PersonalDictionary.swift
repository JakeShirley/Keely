import Foundation

/// On-device personal dictionary: learned words, learned word pairs and
/// words the user asked never to be suggested. Stored as a small JSON file in
/// the keyboard's own container, so it works without Full Access. Nothing
/// leaves the device.
public final class PersonalDictionary {
    struct Snapshot: Codable {
        var words: [String: Int] = [:]
        var pairs: [String: [String: Int]] = [:]
        var forgotten: Set<String> = []
        var pending: [String: Int] = [:]
    }

    public static let maxWords = 5000
    public static let maxPairsPerWord = 12
    /// Unknown words are learned after being committed this many times.
    public static let learnThreshold = 2

    private var snap = Snapshot()
    private let fileURL: URL?
    private var dirty = false

    public init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let s = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snap = s
        }
    }

    public var words: [String: Int] { snap.words }

    public func contains(_ word: String) -> Bool { snap.words[word] != nil }

    public func containsCaseInsensitive(_ word: String) -> Bool {
        let l = word.lowercased()
        return snap.words.keys.contains { $0.lowercased() == l }
    }

    public func isForgotten(_ word: String) -> Bool { snap.forgotten.contains(word.lowercased()) }

    /// Adds a word immediately (e.g. after the user undid an autocorrection).
    public func learn(_ word: String) {
        guard isLearnable(word) else { return }
        snap.forgotten.remove(word.lowercased())
        snap.pending[word] = nil
        snap.words[word, default: 0] += 1
        trim()
        dirty = true
    }

    /// Records a committed word that the lexicon does not know. It is learned
    /// once it has been committed `learnThreshold` times.
    public func noteUnknownWordCommitted(_ word: String) {
        guard isLearnable(word), !isForgotten(word) else { return }
        if snap.words[word] != nil { snap.words[word]! += 1; dirty = true; return }
        let n = snap.pending[word, default: 0] + 1
        if n >= Self.learnThreshold { learn(word) } else { snap.pending[word] = n; dirty = true }
        if snap.pending.count > 500 { snap.pending.removeAll() }
    }

    public func noteKnownWordUsed(_ word: String) {
        if snap.words[word] != nil { snap.words[word]! += 1; dirty = true }
    }

    public func notePair(previous: String, next: String) {
        guard isLearnable(next) else { return }
        let p = previous.lowercased()
        var row = snap.pairs[p, default: [:]]
        row[next, default: 0] += 1
        if row.count > Self.maxPairsPerWord, let weakest = row.min(by: { $0.value < $1.value })?.key { row[weakest] = nil }
        snap.pairs[p] = row
        if snap.pairs.count > Self.maxWords { snap.pairs.removeValue(forKey: snap.pairs.keys.first!) }
        dirty = true
    }

    public func pairs(after previous: String) -> [(word: String, count: Int)] {
        (snap.pairs[previous.lowercased()] ?? [:]).map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
    }

    /// Long-press "forget" from the suggestion strip.
    public func forget(_ word: String) {
        snap.words[word] = nil
        snap.pending[word] = nil
        snap.forgotten.insert(word.lowercased())
        for key in snap.pairs.keys { snap.pairs[key]?[word] = nil }
        dirty = true
    }

    public func clear() {
        snap = Snapshot()
        dirty = true
        save()
    }

    public func save() {
        guard dirty, let fileURL else { return }
        dirty = false
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snap).write(to: fileURL, options: .atomic)
        } catch {
            dirty = true
        }
    }

    private func isLearnable(_ word: String) -> Bool {
        word.count >= 2 && word.count <= 32 && word.contains(where: \.isLetter) && !word.contains(where: { $0.isNumber || $0.isWhitespace })
    }

    private func trim() {
        guard snap.words.count > Self.maxWords else { return }
        let sorted = snap.words.sorted { $0.value < $1.value }
        for (w, _) in sorted.prefix(snap.words.count - Self.maxWords) { snap.words[w] = nil }
    }
}
