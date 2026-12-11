import TextEngine
import UIKit

/// Adapts `UITextDocumentProxy` to the engine's `TextDocument`. Reads the
/// proxy fresh on every access because hosts update it asynchronously.
final class ProxyDocument: TextDocument {
    private weak var controller: UIInputViewController?
    private let fallbackID = UUID()

    init(controller: UIInputViewController) {
        self.controller = controller
    }

    private var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }

    var contextBefore: String? { proxy?.documentContextBeforeInput }
    var contextAfter: String? { proxy?.documentContextAfterInput }
    var selectedText: String? { proxy?.selectedText }
    /// `documentIdentifier` is imported as non-optional `UUID`, but UIKit can
    /// return nil (e.g. before a host connects), which would trap during
    /// bridging. Read it through Objective-C so nil maps to a stable fallback.
    var documentIdentifier: UUID {
        guard let object = proxy as? NSObject,
              let id = object.value(forKey: "documentIdentifier") as? NSUUID else { return fallbackID }
        return id as UUID
    }

    var traits: TextTraits {
        guard let p = proxy else { return TextTraits() }
        var t = TextTraits()
        t.keyboardType = Self.map(p.keyboardType ?? .default)
        t.autocapitalization = Self.map(p.autocapitalizationType ?? .sentences)
        switch p.autocorrectionType ?? .default {
        case .no: t.autocorrection = false
        case .yes: t.autocorrection = true
        default: t.autocorrection = nil
        }
        switch p.spellCheckingType ?? .default {
        case .no: t.spellChecking = false
        case .yes: t.spellChecking = true
        default: t.spellChecking = nil
        }
        t.returnKey = Self.map(p.returnKeyType ?? .default)
        t.enablesReturnKeyAutomatically = p.enablesReturnKeyAutomatically ?? false
        t.isSecureTextEntry = p.isSecureTextEntry ?? false
        return t
    }

    func insertText(_ text: String) { proxy?.insertText(text) }
    func deleteBackward() { proxy?.deleteBackward() }
    func adjustTextPosition(byCharacterOffset offset: Int) { proxy?.adjustTextPosition(byCharacterOffset: offset) }

    static func map(_ t: UIKeyboardType) -> KeyboardInputType {
        switch t {
        case .asciiCapable, .asciiCapableNumberPad: return .asciiCapable
        case .URL: return .url
        case .emailAddress: return .emailAddress
        case .numbersAndPunctuation: return .numbersAndPunctuation
        case .numberPad: return .numberPad
        case .phonePad, .namePhonePad: return .phonePad
        case .decimalPad: return .decimalPad
        case .twitter: return .twitter
        case .webSearch: return .webSearch
        default: return .default
        }
    }

    static func map(_ t: UITextAutocapitalizationType) -> AutocapitalizationMode {
        switch t {
        case .none: return .none
        case .words: return .words
        case .allCharacters: return .allCharacters
        default: return .sentences
        }
    }

    static func map(_ t: UIReturnKeyType) -> ReturnKeyKind {
        switch t {
        case .go: return .go
        case .google, .yahoo, .search: return .search
        case .join: return .join
        case .next: return .next
        case .route: return .route
        case .send: return .send
        case .done: return .done
        case .emergencyCall: return .emergencyCall
        case .continue: return .continue
        default: return .default
        }
    }
}
