import Foundation

/// Pure functions over the text before the cursor.
public enum TextContext {
    public static func isWordCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "'" || c == "\u{2019}" || c.unicodeScalars.allSatisfy { $0.properties.generalCategory == .nonspacingMark }
    }

    /// The partial word immediately before the cursor ("" after a space).
    public static func currentWord(_ before: String?) -> String {
        guard let before else { return "" }
        var chars: [Character] = []
        for c in before.reversed() {
            guard isWordCharacter(c) else { break }
            chars.append(c)
        }
        // Leading apostrophes are quotes, not part of the word.
        while let last = chars.last, last == "'" || last == "\u{2019}" { chars.removeLast() }
        return String(chars.reversed())
    }

    /// The last complete word before the current one, or nil if a sentence
    /// boundary (., !, ?, newline) comes first.
    public static func previousWord(_ before: String?) -> String? {
        guard var s = before else { return nil }
        s.removeLast(currentWord(before).count)
        while let last = s.last, last == " " || last == "\t" { s.removeLast() }
        guard let last = s.last, isWordCharacter(last) else { return nil }
        let w = currentWord(s)
        return w.isEmpty ? nil : w
    }

    /// Up to `maxCount` completed words preceding the current word in the same
    /// sentence (left-to-right order). Stops at sentence terminators and newlines,
    /// while stepping over mid-sentence punctuation such as commas.
    public static func previousWords(_ before: String?, maxCount: Int = 10) -> [String] {
        guard var s = before, maxCount > 0 else { return [] }
        s.removeLast(currentWord(before).count)
        var words: [String] = []
        words.reserveCapacity(min(maxCount, 10))
        while words.count < maxCount {
            while let last = s.last, last == " " || last == "\t" || last == "\u{00A0}" {
                s.removeLast()
            }
            guard let last = s.last else { break }
            if last.isNewline || ".!?\u{203D}\u{2026}".contains(last) { break }
            if ",;:\"'()[]\u{201C}\u{201D}\u{2018}\u{2019}-–—".contains(last) {
                s.removeLast()
                continue
            }
            guard isWordCharacter(last) else { break }
            let w = currentWord(s)
            guard !w.isEmpty else { break }
            words.append(w)
            s.removeLast(w.count)
        }
        return words.reversed()
    }

    /// True at the beginning of a document, after a newline, or after
    /// sentence-ending punctuation followed by whitespace. An empty or nil
    /// context counts as a sentence start (fixes "no auto-cap in a new message").
    public static func isSentenceStart(_ before: String?) -> Bool {
        guard let before, !before.isEmpty else { return true }
        let trimmed = before.reversed().drop(while: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
        let hadSpace = trimmed.count < before.count
        guard let last = trimmed.first else { return true }
        if last.isNewline { return true }
        if ".!?\u{203D}\u{2026}".contains(last) { return hadSpace }
        // Closing quotes/brackets after a terminator: `He said "hi." `
        if "\"'\u{201D}\u{2019})]".contains(last), hadSpace {
            if let p = trimmed.dropFirst().first, ".!?".contains(p) { return true }
        }
        return false
    }

    public static func shouldAutoCapitalize(_ before: String?, mode: AutocapitalizationMode) -> Bool {
        switch mode {
        case .none: return false
        case .allCharacters: return true
        case .words:
            guard let last = before?.last else { return true }
            return last.isWhitespace || last.isNewline
        case .sentences:
            return isSentenceStart(before)
        }
    }

    /// Characters to delete for one "delete word" step: trailing whitespace,
    /// then either a word or a run of punctuation.
    public static func wordDeletionLength(_ before: String?) -> Int {
        guard let before, !before.isEmpty else { return 0 }
        var count = 0
        var it = before.reversed().makeIterator()
        var pending: Character? = it.next()
        while let c = pending, c.isWhitespace, !c.isNewline { count += 1; pending = it.next() }
        guard let first = pending else { return count }
        if first.isNewline { return count == 0 ? 1 : count }
        let wordMode = isWordCharacter(first)
        while let c = pending, !c.isWhitespace, isWordCharacter(c) == wordMode {
            count += 1
            pending = it.next()
        }
        return count
    }

    /// Total characters for `words` consecutive word deletions.
    public static func deletionLength(words: Int, before: String?) -> Int {
        guard var s = before, words > 0 else { return 0 }
        var total = 0
        for _ in 0 ..< words {
            let n = wordDeletionLength(s)
            if n == 0 { break }
            total += n
            s.removeLast(n)
        }
        return total
    }
}
