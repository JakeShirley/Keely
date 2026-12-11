import Foundation

public enum KeyboardInputType: Sendable, Equatable {
    case `default`, asciiCapable, url, emailAddress, numbersAndPunctuation, numberPad, phonePad, decimalPad, twitter, webSearch
}

public enum AutocapitalizationMode: Sendable, Equatable { case none, words, sentences, allCharacters }

public enum ReturnKeyKind: Sendable, Equatable {
    case `default`, go, join, next, route, search, send, done, emergencyCall, `continue`

    public var title: String {
        switch self {
        case .default: return "return"
        case .go: return "go"
        case .join: return "join"
        case .next: return "next"
        case .route: return "route"
        case .search: return "Search"
        case .send: return "send"
        case .done: return "done"
        case .emergencyCall: return "call"
        case .continue: return "continue"
        }
    }

    /// Gboard highlights action-style return keys with the accent color.
    public var isAction: Bool { self != .default }
}

/// Host text field traits, mirrored from `UITextInputTraits` without UIKit.
public struct TextTraits: Sendable, Equatable {
    public var keyboardType: KeyboardInputType = .default
    public var autocapitalization: AutocapitalizationMode = .sentences
    /// `nil` = host did not specify (treated as enabled).
    public var autocorrection: Bool?
    public var spellChecking: Bool?
    public var returnKey: ReturnKeyKind = .default
    public var enablesReturnKeyAutomatically = false
    public var isSecureTextEntry = false

    public init() {}

    /// Whether autocorrect and suggestions are appropriate for this field.
    public var allowsAutocorrection: Bool {
        if autocorrection == false || isSecureTextEntry { return false }
        switch keyboardType {
        case .url, .emailAddress, .numberPad, .phonePad, .decimalPad, .numbersAndPunctuation: return false
        default: return true
        }
    }

    public var allowsSuggestions: Bool { allowsAutocorrection || spellChecking == true }
}

/// The subset of `UITextDocumentProxy` the engine needs. The keyboard
/// extension adapts the real proxy; tests use `InMemoryTextDocument`.
public protocol TextDocument: AnyObject {
    var contextBefore: String? { get }
    var contextAfter: String? { get }
    var selectedText: String? { get }
    var documentIdentifier: UUID { get }
    var traits: TextTraits { get }
    func insertText(_ text: String)
    func deleteBackward()
    func adjustTextPosition(byCharacterOffset offset: Int)
}

/// A simple editable buffer with a cursor, used in tests and previews.
public final class InMemoryTextDocument: TextDocument {
    public private(set) var text: String
    public private(set) var cursor: String.Index
    public var documentIdentifier = UUID()
    public var traits = TextTraits()
    /// When set, `contextBefore` is truncated like some hosts do.
    public var contextLimit: Int?

    public init(_ text: String = "") {
        self.text = text
        cursor = text.endIndex
    }

    public var contextBefore: String? {
        let s = String(text[..<cursor])
        if let contextLimit, s.count > contextLimit { return String(s.suffix(contextLimit)) }
        return s.isEmpty ? nil : s
    }

    public var contextAfter: String? {
        let s = String(text[cursor...])
        return s.isEmpty ? nil : s
    }

    public var selectedText: String? { nil }

    public func insertText(_ s: String) {
        let offset = text.distance(from: text.startIndex, to: cursor)
        text.insert(contentsOf: s, at: cursor)
        cursor = text.index(text.startIndex, offsetBy: offset + s.count)
    }

    public func deleteBackward() {
        guard cursor > text.startIndex else { return }
        let prev = text.index(before: cursor)
        let offset = text.distance(from: text.startIndex, to: prev)
        text.remove(at: prev)
        cursor = text.index(text.startIndex, offsetBy: offset)
    }

    public func adjustTextPosition(byCharacterOffset offset: Int) {
        let current = text.distance(from: text.startIndex, to: cursor)
        let target = max(0, min(text.count, current + offset))
        cursor = text.index(text.startIndex, offsetBy: target)
    }

    public func reset(_ newText: String = "") {
        text = newText
        cursor = text.endIndex
        documentIdentifier = UUID()
    }
}
