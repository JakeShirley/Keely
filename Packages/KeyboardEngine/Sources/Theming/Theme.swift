import Foundation

/// sRGB color stored as "#RRGGBB" or "#RRGGBBAA" in JSON.
public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        // Quantize to 8 bits so values survive the hex JSON round trip unchanged.
        func q(_ x: Double) -> Double { (max(0, min(1, x)) * 255).rounded() / 255 }
        self.r = q(r); self.g = q(g); self.b = q(b); self.a = q(a)
    }

    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            self.init(Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
        } else {
            self.init(Double((v >> 24) & 0xFF) / 255, Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
        }
    }

    public static func hex(_ s: String) -> RGBA { RGBA(hex: s)! }

    public var hexString: String {
        func c(_ x: Double) -> String { String(format: "%02X", Int((max(0, min(1, x)) * 255).rounded())) }
        return "#" + c(r) + c(g) + c(b) + (a < 1 ? c(a) : "")
    }

    public func withAlpha(_ alpha: Double) -> RGBA { RGBA(r, g, b, alpha) }

    /// Relative luminance (WCAG).
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    public var isDark: Bool { luminance < 0.4 }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let c = RGBA(hex: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad color \(s)"))
        }
        self = c
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hexString)
    }
}

/// Every color the keyboard draws. Token names match docs/design-spec.md.
public struct KeyboardPalette: Codable, Hashable, Sendable {
    public var background: RGBA
    public var toolbarBackground: RGBA
    public var keyFill: RGBA
    public var functionKeyFill: RGBA
    public var keyText: RGBA
    public var secondaryText: RGBA
    public var accent: RGBA
    public var accentText: RGBA
    public var popupFill: RGBA
    public var divider: RGBA
    public var searchFieldFill: RGBA
    public var placeholderText: RGBA
    public var keyShadow: RGBA

    public init(background: RGBA, toolbarBackground: RGBA, keyFill: RGBA, functionKeyFill: RGBA, keyText: RGBA,
                secondaryText: RGBA, accent: RGBA, accentText: RGBA, popupFill: RGBA, divider: RGBA,
                searchFieldFill: RGBA, placeholderText: RGBA, keyShadow: RGBA) {
        self.background = background; self.toolbarBackground = toolbarBackground; self.keyFill = keyFill
        self.functionKeyFill = functionKeyFill; self.keyText = keyText; self.secondaryText = secondaryText
        self.accent = accent; self.accentText = accentText; self.popupFill = popupFill; self.divider = divider
        self.searchFieldFill = searchFieldFill; self.placeholderText = placeholderText; self.keyShadow = keyShadow
    }

    /// Measured from the reference dark screenshots (IMG_0240–0244).
    public static let dark = KeyboardPalette(
        background: .hex("#1E1E1E"), toolbarBackground: .hex("#212121"),
        keyFill: .hex("#424242"), functionKeyFill: .hex("#303030"),
        keyText: .hex("#FCFCFC"), secondaryText: .hex("#9E9E9E"),
        accent: .hex("#5383EC"), accentText: .hex("#FFFFFF"),
        popupFill: .hex("#555555"), divider: .hex("#1C1C1C"),
        searchFieldFill: .hex("#424242"), placeholderText: .hex("#8A8A8A"),
        keyShadow: .hex("#00000000"))

    /// Approximation pending a light-theme capture (see docs/design-spec.md).
    public static let light = KeyboardPalette(
        background: .hex("#E8EAED"), toolbarBackground: .hex("#EEF0F2"),
        keyFill: .hex("#FFFFFF"), functionKeyFill: .hex("#C9CDD3"),
        keyText: .hex("#202124"), secondaryText: .hex("#5F6368"),
        accent: .hex("#1A73E8"), accentText: .hex("#FFFFFF"),
        popupFill: .hex("#FFFFFF"), divider: .hex("#DADCE0"),
        searchFieldFill: .hex("#FFFFFF"), placeholderText: .hex("#80868B"),
        keyShadow: .hex("#0000002E"))

    /// Builds a palette for a solid-color theme from one base color.
    public static func tinted(_ base: RGBA, accent: RGBA? = nil) -> KeyboardPalette {
        let dark = base.isDark
        func mix(_ a: RGBA, _ b: RGBA, _ t: Double) -> RGBA { RGBA(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t) }
        let white = RGBA(1, 1, 1), black = RGBA(0, 0, 0)
        let text = dark ? RGBA.hex("#FCFCFC") : RGBA.hex("#202124")
        return KeyboardPalette(
            background: base, toolbarBackground: mix(base, dark ? white : black, 0.03),
            keyFill: mix(base, dark ? white : white, dark ? 0.16 : 0.75),
            functionKeyFill: mix(base, dark ? white : black, dark ? 0.07 : 0.12),
            keyText: text, secondaryText: text.withAlpha(0.6),
            accent: accent ?? (dark ? .hex("#8AB4F8") : .hex("#1A73E8")), accentText: .hex("#FFFFFF"),
            popupFill: mix(base, white, dark ? 0.24 : 0.9), divider: mix(base, black, 0.15),
            searchFieldFill: mix(base, white, dark ? 0.16 : 0.75), placeholderText: text.withAlpha(0.55),
            keyShadow: dark ? .hex("#00000000") : .hex("#0000002E"))
    }
}

public struct KeyboardTheme: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var palette: KeyboardPalette
    /// File name of a downsampled photo inside the App Group `Themes/` folder.
    public var backgroundImage: String?
    /// Dims the photo so keys stay legible (0...1).
    public var imageDim: Double
    public var keyBorders: Bool
    /// Use the iOS 26 Liquid Glass material behind the keys instead of a solid fill.
    public var glass: Bool

    public init(id: String, name: String, palette: KeyboardPalette, backgroundImage: String? = nil,
                imageDim: Double = 0.3, keyBorders: Bool = true, glass: Bool = false) {
        self.id = id; self.name = name; self.palette = palette; self.backgroundImage = backgroundImage
        self.imageDim = imageDim; self.keyBorders = keyBorders; self.glass = glass
    }

    public var isDark: Bool { palette.background.isDark }

    /// Whether the keyboard should draw no background of its own and let the
    /// system's (iOS 26+ Liquid Glass) keyboard panel show through. True for
    /// the default and glass themes when their light/dark matches the current
    /// appearance; the system panel's color follows the appearance, not the theme.
    public func prefersSystemBackground(isDarkAppearance: Bool) -> Bool {
        guard backgroundImage == nil else { return false }
        let systemStyled = glass || id == KeyboardTheme.defaultLight.id || id == KeyboardTheme.defaultDark.id
        return systemStyled && isDark == isDarkAppearance
    }

    public static let defaultDark = KeyboardTheme(id: "dark", name: "Dark", palette: .dark)
    public static let defaultLight = KeyboardTheme(id: "light", name: "Light", palette: .light)

    public static let builtIn: [KeyboardTheme] = [
        defaultLight,
        defaultDark,
        KeyboardTheme(id: "glass-light", name: "Glass Light", palette: .light, glass: true),
        KeyboardTheme(id: "glass-dark", name: "Glass Dark", palette: .dark, glass: true),
        KeyboardTheme(id: "black", name: "Black", palette: .tinted(.hex("#000000"))),
        KeyboardTheme(id: "blue-grey", name: "Blue Grey", palette: .tinted(.hex("#263238"), accent: .hex("#80CBC4"))),
        KeyboardTheme(id: "ocean", name: "Ocean", palette: .tinted(.hex("#0B3D91"))),
        KeyboardTheme(id: "forest", name: "Forest", palette: .tinted(.hex("#1B5E20"), accent: .hex("#A5D6A7"))),
        KeyboardTheme(id: "plum", name: "Plum", palette: .tinted(.hex("#4A148C"), accent: .hex("#CE93D8"))),
        KeyboardTheme(id: "rose", name: "Rose", palette: .tinted(.hex("#F8BBD0"), accent: .hex("#AD1457"))),
        KeyboardTheme(id: "sand", name: "Sand", palette: .tinted(.hex("#EFE6D5"), accent: .hex("#8D6E63"))),
        KeyboardTheme(id: "mint", name: "Mint", palette: .tinted(.hex("#D7F5E7"), accent: .hex("#00897B"))),
    ]
}

/// Separate light/dark slots. The reference keyboard loses custom themes in
/// dark mode; keeping both slots explicit avoids that whole class of bug.
public struct ThemeSelection: Codable, Hashable, Sendable {
    public var lightThemeID: String = KeyboardTheme.defaultLight.id
    public var darkThemeID: String = KeyboardTheme.defaultDark.id
    /// When false, `lightThemeID` is used in both appearances.
    public var followSystemAppearance = true
    public init() {}
}

/// App Group storage for themes. Written by the container app, read by the keyboard.
public final class ThemeStore {
    static let selectionKey = "keyboard.themeSelection.v1"
    static let customKey = "keyboard.customThemes.v1"

    public let defaults: UserDefaults
    public let imagesDirectory: URL?

    public init(defaults: UserDefaults, sharedContainer: URL?) {
        self.defaults = defaults
        imagesDirectory = sharedContainer?.appendingPathComponent("Themes", isDirectory: true)
    }

    public var selection: ThemeSelection {
        get {
            guard let d = defaults.data(forKey: Self.selectionKey), let s = try? JSONDecoder().decode(ThemeSelection.self, from: d) else { return ThemeSelection() }
            return s
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.selectionKey) }
    }

    public var customThemes: [KeyboardTheme] {
        get {
            guard let d = defaults.data(forKey: Self.customKey), let t = try? JSONDecoder().decode([KeyboardTheme].self, from: d) else { return [] }
            return t
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.customKey) }
    }

    public var allThemes: [KeyboardTheme] { KeyboardTheme.builtIn + customThemes }

    public func theme(id: String) -> KeyboardTheme? { allThemes.first { $0.id == id } }

    /// The theme for the current appearance. Falls back to the default for
    /// that appearance, never to the other slot.
    public func resolve(isDarkAppearance: Bool) -> KeyboardTheme {
        let sel = selection
        let id = (isDarkAppearance && sel.followSystemAppearance) ? sel.darkThemeID : sel.lightThemeID
        if let t = theme(id: id) { return t }
        return isDarkAppearance && sel.followSystemAppearance ? .defaultDark : .defaultLight
    }

    public func imageURL(for theme: KeyboardTheme) -> URL? {
        guard let name = theme.backgroundImage else { return nil }
        return imagesDirectory?.appendingPathComponent(name)
    }

    public func upsert(_ theme: KeyboardTheme) {
        var all = customThemes
        if let i = all.firstIndex(where: { $0.id == theme.id }) { all[i] = theme } else { all.append(theme) }
        customThemes = all
    }

    public func delete(id: String) {
        if let t = customThemes.first(where: { $0.id == id }), let url = imageURL(for: t) {
            try? FileManager.default.removeItem(at: url)
        }
        customThemes.removeAll { $0.id == id }
        var sel = selection
        if sel.lightThemeID == id { sel.lightThemeID = KeyboardTheme.defaultLight.id }
        if sel.darkThemeID == id { sel.darkThemeID = KeyboardTheme.defaultDark.id }
        selection = sel
    }
}
