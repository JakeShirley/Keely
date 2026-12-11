import Foundation

public enum ShiftState: Hashable, Sendable {
    case off
    /// One-shot: the next letter is uppercase.
    case on
    /// Caps lock (double-tap shift).
    case locked

    public var isUppercase: Bool { self != .off }
}

/// What a suggestion slot represents (drives styling and accept behavior).
public enum SuggestionKind: Hashable, Sendable {
    /// The literal typed word, shown in quotes when autocorrect would change it.
    case typed
    /// The autocorrect target (bold, center).
    case autocorrection
    case candidate
    case prediction
    case emoji
}

public struct SuggestionItem: Hashable, Sendable {
    public var text: String
    public var kind: SuggestionKind
    public init(_ text: String, kind: SuggestionKind) { self.text = text; self.kind = kind }

    /// Display string for the strip.
    public var displayText: String { kind == .typed ? "\u{201C}\(text)\u{201D}" : text }
}

/// Three-slot suggestion strip. Slot 1 (center) is the best guess, like the
/// reference keyboard.
public struct SuggestionStrip: Equatable, Sendable {
    public var slots: [SuggestionItem?]
    public var isPrediction: Bool

    public init(slots: [SuggestionItem?] = [nil, nil, nil], isPrediction: Bool = false) {
        self.slots = slots; self.isPrediction = isPrediction
    }

    public static let empty = SuggestionStrip()
    public var isEmpty: Bool { slots.allSatisfy { $0 == nil } }
}
