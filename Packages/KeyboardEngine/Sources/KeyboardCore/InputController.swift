import Foundation
import TextEngine

/// The keyboard's brain: turns key events into text edits, tracks the word
/// being composed (with touch points for spatial autocorrect), and maintains
/// page, shift and suggestion state for the UI. It holds no UIKit types, so
/// every behavior is unit tested against `InMemoryTextDocument`.
public final class InputController {
    public var document: TextDocument
    public var settings: KeyboardSettings { didSet { applySettings(); refresh() } }
    /// `nil` until the lexicon finishes loading off the main thread; typing works without it.
    public var engine: SuggestionEngine? { didSet { applySettings(); refresh() } }
    public let personal: PersonalDictionary
    /// Supplies an emoji for a word ("pizza" -> "🍕") when emoji suggestions are on.
    public var emojiForWord: ((String) -> String?)?
    public var onChange: (() -> Void)?
    public var now: () -> Date = Date.init
    /// Set by the view from `needsInputModeSwitchKey`.
    public var needsGlobe = true { didSet { if oldValue != needsGlobe { onChange?() } } }

    public private(set) var page: KeyboardPage = .letters
    public private(set) var shift: ShiftState = .off
    public private(set) var strip: SuggestionStrip = .empty
    /// Text that a pending swipe-left-on-backspace would delete (shown in the strip).
    public private(set) var deletionPreview: String?

    private var composing: [TypedKey] = []
    private var lastAutocorrection: (original: String, corrected: String, delimiter: String)?
    private var rejected: Set<String> = []
    private var lastSpaceAt: Date?
    private var lastShiftTapAt: Date?
    private var manualShift = false
    private var autoSpaceInserted = false
    /// A word picked from the strip; committing it later skips autocorrect and learning.
    private var acceptedWord: String?
    /// The text expected right before the cursor after the pick, so acceptance
    /// doesn't carry over to another occurrence after the user moves the cursor.
    private var acceptedContext = ""
    private var documentID: UUID?

    static let doubleTapInterval: TimeInterval = 0.35
    static let doubleSpaceInterval: TimeInterval = 1.0
    static let autocorrectDelimiters: Set<String> = [" ", ".", ",", "!", "?", ";", ":", ")", "\"", "\n"]
    static let reattachPunctuation: Set<String> = [".", ",", "!", "?", ";", ":"]

    public init(document: TextDocument, settings: KeyboardSettings = KeyboardSettings(), personal: PersonalDictionary) {
        self.document = document
        self.settings = settings
        self.personal = personal
        reset()
    }

    // MARK: State for the UI

    public var layoutContext: LayoutContext {
        var c = LayoutContext()
        c.page = page
        c.shift = shift
        c.numberRow = settings.numberRow && page == .letters
        c.needsGlobe = needsGlobe
        c.inputType = document.traits.keyboardType
        c.returnKey = document.traits.returnKey
        return c
    }

    public var composingWord: String { composing.map(\.text).joined() }

    private var canAutocorrect: Bool { settings.autocorrect && document.traits.allowsAutocorrection }

    // MARK: Events

    public func handle(_ action: KeyAction, touch: TouchOffset? = nil) {
        switch action {
        case .character(let s): insertCharacter(s, touch: touch)
        case .shift: tapShift()
        case .backspace: backspace()
        case .space: space()
        case .returnKey: returnKey()
        case .page(let p): setPage(p)
        case .globe, .emoji: break // handled by the view controller
        }
    }

    public func insertCharacter(_ s: String, touch: TouchOffset? = nil) {
        deletionPreview = nil
        manualShift = false
        syncComposing()
        let upper = s.uppercased()
        let text = (shift.isUppercase && page == .letters && upper.count == s.count) ? upper : s
        let isApostrophe = text == "'" || text == "\u{2019}"
        let isWordChar = text.count == 1 && TextContext.isWordCharacter(text.first!) && !(isApostrophe && composing.isEmpty)

        if isWordChar {
            document.insertText(text)
            composing.append(TypedKey(text, touch: touch))
            lastAutocorrection = nil
            acceptedWord = nil
            autoSpaceInserted = false
            if shift == .on { shift = .off }
        } else {
            if autoSpaceInserted, Self.reattachPunctuation.contains(text) {
                // "hello |" + "," => "hello, |"
                document.deleteBackward()
                document.insertText(text + " ")
                autoSpaceInserted = true
            } else if !composing.isEmpty, Self.autocorrectDelimiters.contains(text) {
                commitWord(delimiter: text)
            } else {
                document.insertText(text)
                composing = []
                lastAutocorrection = nil
                autoSpaceInserted = false
            }
            if page != .letters, isApostrophe { page = .letters }
            updateAutoShift()
        }
        lastSpaceAt = nil
        changed()
    }

    public func space() {
        deletionPreview = nil
        manualShift = false
        syncComposing()
        let t = now()
        if settings.doubleSpacePeriod, composing.isEmpty, let last = lastSpaceAt, t.timeIntervalSince(last) < Self.doubleSpaceInterval,
           let before = document.contextBefore, before.hasSuffix(" "), !before.hasSuffix("  "),
           let ch = before.dropLast().last, ch.isLetter || ch.isNumber || "\")'\u{2019}".contains(ch) {
            document.deleteBackward()
            document.insertText(". ")
            lastSpaceAt = nil
            lastAutocorrection = nil
            autoSpaceInserted = false
            updateAutoShift()
            changed()
            return
        }
        if !composing.isEmpty {
            commitWord(delimiter: " ")
        } else {
            document.insertText(" ")
            lastAutocorrection = nil
        }
        autoSpaceInserted = false
        lastSpaceAt = t
        if page != .letters { page = .letters }
        updateAutoShift()
        changed()
    }

    public func returnKey() {
        deletionPreview = nil
        manualShift = false
        syncComposing()
        if !composing.isEmpty { commitWord(delimiter: "\n") } else { document.insertText("\n") }
        lastAutocorrection = nil
        autoSpaceInserted = false
        lastSpaceAt = nil
        updateAutoShift()
        changed()
    }

    public func backspace() {
        deletionPreview = nil
        manualShift = false
        lastSpaceAt = nil
        if let ac = lastAutocorrection, let before = document.contextBefore, before.hasSuffix(ac.corrected + ac.delimiter) {
            // Undo autocorrect: restore what the user typed and stop correcting it.
            delete((ac.corrected + ac.delimiter).count)
            document.insertText(ac.original)
            rejected.insert(ac.original.lowercased())
            personal.learn(ac.original)
            composing = ac.original.map { TypedKey(String($0)) }
            lastAutocorrection = nil
            autoSpaceInserted = false
            updateAutoShift()
            changed()
            return
        }
        lastAutocorrection = nil
        acceptedWord = nil
        autoSpaceInserted = false
        syncComposing()
        let hadSelection = !(document.selectedText ?? "").isEmpty
        document.deleteBackward()
        if hadSelection { composing = [] } else if !composing.isEmpty { composing.removeLast() }
        syncComposing()
        updateAutoShift()
        changed()
    }

    /// One "delete word" step (backspace hold acceleration).
    public func deleteWordBackward() {
        deleteWords(1)
    }

    /// Swipe-left-on-backspace commit.
    public func deleteWords(_ count: Int) {
        deletionPreview = nil
        lastAutocorrection = nil
        acceptedWord = nil
        autoSpaceInserted = false
        delete(TextContext.deletionLength(words: count, before: document.contextBefore))
        composing = []
        syncComposing()
        updateAutoShift()
        changed()
    }

    /// Swipe-left-on-backspace preview. iOS keyboards cannot select host text,
    /// so the words to be deleted are shown in the suggestion strip instead.
    public func previewDeletion(words count: Int) {
        let before = document.contextBefore ?? ""
        let n = TextContext.deletionLength(words: count, before: before)
        let preview = n > 0 ? String(before.suffix(n)).trimmingCharacters(in: .whitespacesAndNewlines) : nil
        if preview != deletionPreview {
            deletionPreview = (preview?.isEmpty ?? true) ? nil : preview
            onChange?()
        }
    }

    public func cancelDeletionPreview() {
        guard deletionPreview != nil else { return }
        deletionPreview = nil
        onChange?()
    }

    public func tapShift() {
        let t = now()
        let isDoubleTap = lastShiftTapAt.map { t.timeIntervalSince($0) < Self.doubleTapInterval } ?? false
        if isDoubleTap, settings.capsLock, shift != .locked {
            shift = .locked
        } else {
            switch shift {
            case .off: shift = .on
            case .on, .locked: shift = .off
            }
        }
        lastShiftTapAt = isDoubleTap ? nil : t
        manualShift = true
        onChange?()
    }

    public func setPage(_ p: KeyboardPage) {
        guard p != page else { return }
        page = p
        if p == .letters { updateAutoShift() }
        onChange?()
    }

    /// Spacebar cursor drag. Character offsets only: the platform has no vertical movement API.
    public func moveCursor(by offset: Int) {
        guard offset != 0 else { return }
        document.adjustTextPosition(byCharacterOffset: offset)
        composing = []
        lastAutocorrection = nil
        acceptedWord = nil
        autoSpaceInserted = false
        lastSpaceAt = nil
    }

    /// Ends a cursor drag: re-reads context once the host has applied the moves.
    public func cursorMoveEnded() {
        syncComposing()
        updateAutoShift()
        changed()
    }

    /// Inserts text from panels (emoji, emoticons) without autocorrect.
    public func insertText(_ text: String) {
        deletionPreview = nil
        document.insertText(text)
        composing = []
        lastAutocorrection = nil
        acceptedWord = nil
        autoSpaceInserted = false
        lastSpaceAt = nil
        updateAutoShift()
        changed()
    }

    public func selectSuggestion(at index: Int) {
        guard strip.slots.indices.contains(index), let item = strip.slots[index] else { return }
        syncComposing()
        let previous = TextContext.previousWord(document.contextBefore)
        let space = settings.spaceAfterSuggestion ? " " : ""
        let before = document.contextBefore ?? ""
        switch item.kind {
        case .prediction:
            let lead = before.last.map { !$0.isWhitespace } == true ? " " : ""
            document.insertText(lead + item.text + space)
            if let previous { personal.notePair(previous: previous, next: item.text) }
            finishPick(word: item.text, context: before + lead + item.text, window: before.count)
        case .emoji:
            let needsSpace = !composing.isEmpty
            document.insertText((needsSpace ? " " : "") + item.text + space)
            finishPick(word: nil, context: "", window: 0)
        case .typed, .autocorrection, .candidate:
            let word = composingWord
            delete(word.count)
            document.insertText(item.text + space)
            if item.kind == .typed {
                rejected.insert(word.lowercased())
                personal.learn(word)
            }
            // A split suggestion ("this is") is learned word by word.
            var prev = previous
            for part in item.text.split(separator: " ").map(String.init) {
                if item.kind != .typed, engine?.isKnown(part) == true { personal.noteKnownWordUsed(part) }
                if let prev { personal.notePair(previous: prev, next: part) }
                prev = part
            }
            finishPick(word: item.text, context: before.dropLast(word.count) + item.text, window: before.count)
        }
        lastAutocorrection = nil
        lastSpaceAt = nil
        updateAutoShift()
        changed()
    }

    /// Without a trailing space, a picked word stays the composing word so the
    /// next space or punctuation commits it as-is (no autocorrect, no re-learning).
    private func finishPick(word: String?, context: String, window: Int) {
        if settings.spaceAfterSuggestion {
            composing = []
            acceptedWord = nil
            autoSpaceInserted = true
        } else {
            // Track only the part after any hyphen, since that is what syncComposing
            // reads back (e.g. "Fi" in "Wi-Fi"). Derived from the pick, not the proxy,
            // because hosts update the proxy's context asynchronously.
            let current = word.map { TextContext.currentWord($0) } ?? ""
            composing = current.map { TypedKey(String($0)) }
            acceptedWord = word == nil ? nil : current
            // Never record more than the host just showed us; it may cap the context window.
            acceptedContext = String(context.suffix(min(32, max(window, current.count))))
            autoSpaceInserted = false
        }
    }

    private func isAccepted(_ word: String) -> Bool {
        guard let acceptedWord, acceptedWord == word, let before = document.contextBefore else { return false }
        return before.hasSuffix(acceptedContext)
    }

    /// Long-press on a suggestion: never suggest it again.
    public func forgetSuggestion(at index: Int) {
        guard strip.slots.indices.contains(index), let item = strip.slots[index], item.kind != .emoji else { return }
        personal.forget(item.text)
        personal.save()
        refresh()
        onChange?()
    }

    /// Call from `textDidChange` / `selectionDidChange`.
    public func textDidChange() {
        if document.documentIdentifier != documentID {
            reset()
        } else {
            syncComposing()
            if !manualShift { updateAutoShift() }
        }
        refresh()
        onChange?()
    }

    /// Resets per-field state. A new field always starts at a sentence start
    /// when empty, which fixes the reference keyboard's missing auto-cap in new messages.
    public func reset() {
        documentID = document.documentIdentifier
        composing = []
        lastAutocorrection = nil
        rejected = []
        lastSpaceAt = nil
        lastShiftTapAt = nil
        manualShift = false
        autoSpaceInserted = false
        acceptedWord = nil
        deletionPreview = nil
        switch document.traits.keyboardType {
        case .numbersAndPunctuation, .numberPad, .decimalPad, .phonePad: page = .numbers
        default: page = .letters
        }
        shift = .off
        syncComposing()
        updateAutoShift()
        refresh()
    }

    // MARK: Internals

    private func commitWord(delimiter: String) {
        let word = composingWord
        let previous = TextContext.previousWord(document.contextBefore)
        let contextWords = TextContext.previousWords(document.contextBefore)
        var final = word
        let wasAccepted = isAccepted(word)
        acceptedWord = nil
        lastAutocorrection = nil
        if !word.isEmpty, !wasAccepted, canAutocorrect, let engine, !rejected.contains(word.lowercased()) {
            let result = engine.suggestions(for: composing, previousWord: previous, contextWords: contextWords, autocorrect: true)
            if let correction = result.autocorrection, correction != word {
                delete(word.count)
                document.insertText(correction)
                final = correction
                lastAutocorrection = (word, correction, delimiter)
            }
        }
        if !word.isEmpty, !wasAccepted, document.traits.allowsAutocorrection, let engine {
            // A split correction ("of the") is learned word by word.
            var prev = previous
            for part in final.split(separator: " ").map(String.init) {
                if engine.isKnown(part) { personal.noteKnownWordUsed(part) } else { personal.noteUnknownWordCommitted(part) }
                if let prev { personal.notePair(previous: prev, next: part) }
                prev = part
            }
        }
        document.insertText(delimiter)
        composing = []
        autoSpaceInserted = false
    }

    private func delete(_ count: Int) {
        for _ in 0 ..< max(0, count) { document.deleteBackward() }
    }

    /// Re-derive the composing word from the host if it changed under us
    /// (cursor moved, host edited text, dictation, paste...). Touch data is
    /// only kept while it still matches.
    private func syncComposing() {
        let current = TextContext.currentWord(document.contextBefore)
        if current != composingWord {
            composing = current.map { TypedKey(String($0)) }
        }
    }

    private func updateAutoShift() {
        guard shift != .locked else { return }
        let should = settings.autoCapitalization && page == .letters && composing.isEmpty
            && TextContext.shouldAutoCapitalize(document.contextBefore, mode: document.traits.autocapitalization)
        let allCaps = settings.autoCapitalization && document.traits.autocapitalization == .allCharacters
        shift = (should || allCaps) ? .on : .off
    }

    private func applySettings() {
        engine?.blockOffensive = settings.blockOffensiveWords
    }

    private func changed() {
        refresh()
        onChange?()
    }

    func refresh() {
        guard settings.showSuggestions, document.traits.allowsSuggestions, let engine else {
            strip = .empty
            return
        }
        if composing.isEmpty {
            let before = document.contextBefore
            if let last = before?.last, !last.isWhitespace {
                strip = .empty
                return
            }
            let sentenceStart = TextContext.isSentenceStart(before)
            let previous = TextContext.previousWord(before)
            let contextWords = TextContext.previousWords(before)
            let predictions = engine.predictions(after: previous, contextWords: contextWords, sentenceStart: sentenceStart, limit: 3)
            var slots: [SuggestionItem?] = [nil, nil, nil]
            let order = [1, 0, 2]
            for (i, p) in predictions.prefix(3).enumerated() { slots[order[i]] = SuggestionItem(p, kind: .prediction) }
            if settings.emojiSuggestions, let previous, let emoji = emojiForWord?(previous.lowercased()) {
                slots[2] = SuggestionItem(emoji, kind: .emoji)
            }
            strip = SuggestionStrip(slots: slots, isPrediction: true)
            return
        }

        let typed = composingWord
        let result = engine.suggestions(
            for: composing,
            previousWord: TextContext.previousWord(document.contextBefore),
            contextWords: TextContext.previousWords(document.contextBefore),
            autocorrect: canAutocorrect && !isAccepted(typed) && !rejected.contains(typed.lowercased())
        )
        let center: SuggestionItem
        if let ac = result.autocorrection {
            center = SuggestionItem(ac, kind: .autocorrection)
        } else if result.isTypedKnown || result.candidates.isEmpty {
            center = SuggestionItem(typed, kind: .candidate)
        } else {
            center = SuggestionItem(result.candidates[0], kind: .candidate)
        }
        var used: Set<String> = [center.text]
        var left: SuggestionItem?
        if center.text != typed {
            left = SuggestionItem(typed, kind: .typed)
            used.insert(typed)
        }
        var remaining = result.candidates.filter { !used.contains($0) }.makeIterator()
        if left == nil, let c = remaining.next() { left = SuggestionItem(c, kind: .candidate) }
        var right = remaining.next().map { SuggestionItem($0, kind: .candidate) }
        if settings.emojiSuggestions, let emoji = emojiForWord?(typed.lowercased()) ?? emojiForWord?(center.text.lowercased()) {
            right = SuggestionItem(emoji, kind: .emoji)
        }
        strip = SuggestionStrip(slots: [left, center, right], isPrediction: false)
    }
}
