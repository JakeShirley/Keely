import Foundation
import TextEngine

public enum KeyboardPage: Hashable, Sendable { case letters, numbers, symbols }

public enum KeyAction: Hashable, Sendable {
    case character(String)
    case shift
    case backspace
    case space
    case returnKey
    case page(KeyboardPage)
    case globe
    case emoji
}

/// Visual class of a key. `function` keys use the darker function color.
public enum KeyStyle: Hashable, Sendable { case character, function, space, returnKey }

public struct KeySpec: Hashable, Sendable, Identifiable {
    public var id: String
    public var action: KeyAction
    /// Text label. For letters, the controller applies shift casing.
    public var label: String
    /// SF Symbol name for icon keys.
    public var symbol: String?
    /// Width in key pitches (1.0 = a letter key plus its gap).
    public var width: Double
    public var style: KeyStyle
    /// Long-press choices, first is the default selection.
    public var alternates: [String]
    /// Small secondary glyph drawn in the corner (long-press digit).
    public var hint: String?

    public init(id: String, action: KeyAction, label: String = "", symbol: String? = nil, width: Double = 1,
                style: KeyStyle = .character, alternates: [String] = [], hint: String? = nil) {
        self.id = id; self.action = action; self.label = label; self.symbol = symbol
        self.width = width; self.style = style; self.alternates = alternates; self.hint = hint
    }

    public static func char(_ c: String, alternates: [String] = [], hint: String? = nil, width: Double = 1) -> KeySpec {
        KeySpec(id: "c:\(c)", action: .character(c), label: c, width: width, style: .character, alternates: alternates, hint: hint)
    }

    /// Whether the key shows a magnified preview popup when pressed.
    public var showsPreview: Bool {
        if case .character = action, style == .character { return true }
        return false
    }
}

public enum RowItem: Hashable, Sendable {
    case key(KeySpec)
    case spacer(Double)

    public var width: Double {
        switch self {
        case .key(let k): return k.width
        case .spacer(let w): return w
        }
    }
}

public struct KeyboardRow: Hashable, Sendable {
    public var items: [RowItem]
    public init(_ items: [RowItem]) { self.items = items }
}

/// Everything a layout needs to decide which keys to show.
public struct LayoutContext: Equatable, Sendable {
    public var page: KeyboardPage = .letters
    public var numberRow = false
    /// `UIInputViewController.needsInputModeSwitchKey`. On Face ID iPhones the
    /// system draws its own globe below the keyboard, so ours is omitted.
    public var needsGlobe = true
    public var inputType: KeyboardInputType = .default
    public var returnKey: ReturnKeyKind = .default
    public var shift: ShiftState = .off
    public var rowUnits: Double = 10
    public init() {}
}

/// A language's key arrangement. Add a language by adding a provider and a
/// `LanguagePack`; nothing else in the keyboard is language specific.
public protocol KeyboardLayoutProvider: Sendable {
    func rows(for context: LayoutContext) -> [KeyboardRow]
    /// Spatial model for autocorrect.
    var geometry: KeyGeometry { get }
}

public struct LanguagePack: Sendable {
    public var identifier: String
    public var displayName: String
    public var layout: any KeyboardLayoutProvider
    public var lexiconResources: LexiconStore.Resources?

    public init(identifier: String, displayName: String, layout: any KeyboardLayoutProvider, lexiconResources: LexiconStore.Resources?) {
        self.identifier = identifier; self.displayName = displayName; self.layout = layout; self.lexiconResources = lexiconResources
    }
}

public enum LanguageRegistry {
    /// v1 ships English (US) only; the registry is the extension point.
    public static let all: [LanguagePack] = [
        LanguagePack(identifier: "en_US", displayName: "English (US)", layout: EnglishUSLayout(),
                     lexiconResources: LexiconStore.bundledResources(localeIdentifier: "en_US")),
    ]

    public static func pack(for identifier: String) -> LanguagePack {
        all.first { $0.identifier == identifier } ?? all[0]
    }
}

/// US QWERTY in the reference keyboard's arrangement.
public struct EnglishUSLayout: KeyboardLayoutProvider {
    public init() {}

    public var geometry: KeyGeometry { .qwerty }

    static let letterAlternates: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"],
        "c": ["ç", "ć", "č"],
        "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"],
        "i": ["ì", "į", "ī", "í", "ï", "î"],
        "l": ["ł"],
        "n": ["ñ", "ń"],
        "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
        "s": ["ß", "ś", "š"],
        "u": ["û", "ü", "ù", "ú", "ū"],
        "y": ["ÿ"],
        "z": ["ž", "ź", "ż"],
    ]

    static let symbolAlternates: [String: [String]] = [
        "1": ["¹", "½", "⅓", "¼", "⅛"], "2": ["²", "⅔"], "3": ["³", "¾", "⅜"], "4": ["⁴"], "5": ["⅝"],
        "7": ["⅞"], "0": ["°", "ⁿ", "∅"],
        "-": ["_", "–", "—", "·"], "/": ["\\"], "$": ["¢", "£", "€", "¥", "₩", "₹"], "&": ["§"],
        "\"": ["“", "”", "„", "«", "»"], ".": ["…"], "?": ["¿"], "!": ["¡"], "'": ["‘", "’", "`"],
        "%": ["‰"], "=": ["≠", "≈", "∞"], "<": ["≤", "«"], ">": ["≥", "»"],
    ]

    /// Long-press list for the letters-page period key.
    static let periodAlternates = [",", "?", "!", "'", "\"", ":", ";", "-", "/", "@", "&", "(", ")", "#"]

    public func rows(for ctx: LayoutContext) -> [KeyboardRow] {
        switch ctx.page {
        case .letters: return letterRows(ctx)
        case .numbers: return symbolRows(ctx, row1: "1234567890", row2: ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""], toggle: .symbols)
        case .symbols: return symbolRows(ctx, row1: "[]{}#%^*+=", row2: ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"], toggle: .numbers)
        }
    }

    private func letterRows(_ ctx: LayoutContext) -> [KeyboardRow] {
        let digits = Array("1234567890").map(String.init)
        var rows: [KeyboardRow] = []
        if ctx.numberRow {
            rows.append(KeyboardRow(digits.map { .key(.char($0, alternates: Self.symbolAlternates[$0] ?? [])) }))
        }
        let top = Array("qwertyuiop").map(String.init)
        rows.append(KeyboardRow(top.enumerated().map { i, c in
            // Without a number row, long-press on the top row offers its digit first.
            let alts = ctx.numberRow ? (Self.letterAlternates[c] ?? []) : [digits[i]] + (Self.letterAlternates[c] ?? [])
            return .key(.char(c, alternates: alts, hint: ctx.numberRow ? nil : digits[i]))
        }))
        rows.append(KeyboardRow([.spacer(0.5)] + Array("asdfghjkl").map { .key(.char(String($0), alternates: Self.letterAlternates[String($0)] ?? [])) } + [.spacer(0.5)]))
        rows.append(KeyboardRow(
            [.key(KeySpec(id: "shift", action: .shift, symbol: "shift", width: 1.25, style: .function)), .spacer(0.25)]
                + Array("zxcvbnm").map { .key(.char(String($0), alternates: Self.letterAlternates[String($0)] ?? [])) }
                + [.spacer(0.25), .key(Self.backspace(1.25))]
        ))
        rows.append(bottomRow(ctx, pageKey: KeySpec(id: "page:numbers", action: .page(.numbers), label: "123", width: 1.25, style: .function), lettersPage: true))
        return rows
    }

    private func symbolRows(_ ctx: LayoutContext, row1: String, row2: [String], toggle: KeyboardPage) -> [KeyboardRow] {
        let r1 = Array(row1).map(String.init)
        let toggleKey = KeySpec(id: "page:\(toggle)", action: .page(toggle), label: toggle == .symbols ? "#+=" : "123", width: 1.25, style: .function)
        let r3 = [".", ",", "?", "!", "'"]
        return [
            KeyboardRow(r1.map { .key(.char($0, alternates: Self.symbolAlternates[$0] ?? [])) }),
            KeyboardRow(row2.map { .key(.char($0, alternates: Self.symbolAlternates[$0] ?? [])) }),
            KeyboardRow([.key(toggleKey), .spacer(0.25)] + r3.map { .key(.char($0, alternates: Self.symbolAlternates[$0] ?? [], width: 1.4)) } + [.spacer(0.25), .key(Self.backspace(1.25))]),
            bottomRow(ctx, pageKey: KeySpec(id: "page:letters", action: .page(.letters), label: "ABC", width: 1.25, style: .function), lettersPage: false),
        ]
    }

    static func backspace(_ width: Double) -> KeySpec {
        KeySpec(id: "backspace", action: .backspace, symbol: "delete.left", width: width, style: .function)
    }

    /// Measured from the reference 123 page: ABC 1.25, globe 1.13, emoji 1.1,
    /// return 2.5, space takes the rest. The letters page adds a period key.
    private func bottomRow(_ ctx: LayoutContext, pageKey: KeySpec, lettersPage: Bool) -> KeyboardRow {
        var items: [RowItem] = [.key(pageKey)]
        var used = pageKey.width
        if ctx.needsGlobe {
            items.append(.key(KeySpec(id: "globe", action: .globe, symbol: "globe", width: 1.13, style: .function)))
            used += 1.13
        }
        items.append(.key(KeySpec(id: "emoji", action: .emoji, symbol: "face.smiling", width: 1.1, style: .function)))
        used += 1.1

        var trailing: [KeySpec] = []
        if lettersPage {
            switch ctx.inputType {
            case .emailAddress:
                trailing = [.char("@", width: 1), .char(".", alternates: [".com", ".net", ".org", ".edu"], width: 1)]
            case .url, .webSearch:
                trailing = [.char("/", width: 1), .char(".", alternates: [".com", ".net", ".org", ".edu"], width: 1)]
            default:
                trailing = [KeySpec(id: "c:.", action: .character("."), label: ".", width: 1, style: .function, alternates: Self.periodAlternates)]
            }
        }
        let returnWidth = lettersPage ? 1.75 : 2.5
        let trailingWidth = trailing.reduce(0) { $0 + $1.width } + returnWidth
        let spaceWidth = max(2, ctx.rowUnits - used - trailingWidth)
        items.append(.key(KeySpec(id: "space", action: .space, label: "", width: spaceWidth, style: .space)))
        items += trailing.map { .key($0) }
        items.append(.key(KeySpec(id: "return", action: .returnKey, label: ctx.returnKey.title, width: returnWidth, style: .returnKey)))
        return KeyboardRow(items)
    }
}
