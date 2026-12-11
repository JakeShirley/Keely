import Theming
import UIKit

extension RGBA {
    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: a) }
    var cgColor: CGColor { uiColor.cgColor }
}

/// UIKit-ready colors for one theme, plus an optional downsampled photo.
struct ResolvedTheme {
    let theme: KeyboardTheme
    let background: UIColor
    let toolbarBackground: UIColor
    let keyFill: UIColor
    let keyFillPressed: UIColor
    let functionKeyFill: UIColor
    let functionKeyFillPressed: UIColor
    let keyText: UIColor
    let secondaryText: UIColor
    let accent: UIColor
    let accentText: UIColor
    let popupFill: UIColor
    let divider: UIColor
    let searchFieldFill: UIColor
    let placeholderText: UIColor
    let keyShadow: UIColor
    let backgroundImage: UIImage?

    init(_ theme: KeyboardTheme, image: UIImage? = nil) {
        self.theme = theme
        let p = theme.palette
        // Photo and glass themes let the background show through the keys.
        let keyAlpha: CGFloat = theme.glass ? 0.55 : (image != nil ? 0.78 : 1)
        background = p.background.uiColor
        // The toolbar shares the keyboard background (system panel or theme
        // card); an opaque band would reintroduce a rectangular edge.
        toolbarBackground = .clear
        keyFill = p.keyFill.uiColor.withAlphaComponent(keyAlpha)
        functionKeyFill = p.functionKeyFill.uiColor.withAlphaComponent(keyAlpha)
        let pressTarget: UIColor = theme.isDark ? .white : .black
        keyFillPressed = Self.blend(p.keyFill.uiColor, pressTarget, theme.isDark ? 0.18 : 0.12)
        functionKeyFillPressed = Self.blend(p.functionKeyFill.uiColor, pressTarget, theme.isDark ? 0.18 : 0.12)
        keyText = p.keyText.uiColor
        secondaryText = p.secondaryText.uiColor
        accent = p.accent.uiColor
        accentText = p.accentText.uiColor
        popupFill = p.popupFill.uiColor
        divider = p.divider.uiColor
        searchFieldFill = p.searchFieldFill.uiColor
        placeholderText = p.placeholderText.uiColor
        keyShadow = theme.keyBorders ? p.keyShadow.uiColor : .clear
        backgroundImage = image
    }

    var isDark: Bool { theme.isDark }

    static func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: a1)
    }
}

/// Renders SF Symbols to CGImages once per (name, color, size), so key
/// layers never re-rasterize icons while typing.
final class SymbolCache {
    static let shared = SymbolCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(_ name: String, pointSize: CGFloat, weight: UIImage.SymbolWeight = .regular, color: UIColor) -> UIImage? {
        let key = "\(name)|\(pointSize)|\(weight.rawValue)|\(color.hashValue)" as NSString
        if let img = cache.object(forKey: key) { return img }
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        guard let symbol = UIImage(systemName: name, withConfiguration: config)?.withTintColor(color, renderingMode: .alwaysOriginal) else { return nil }
        let rendered = UIGraphicsImageRenderer(size: symbol.size).image { _ in symbol.draw(at: .zero) }
        cache.setObject(rendered, forKey: key)
        return rendered
    }

    func removeAll() { cache.removeAllObjects() }
}
