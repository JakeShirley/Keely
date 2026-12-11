import XCTest
@testable import Theming

final class ThemingTests: XCTestCase {
    func testHexRoundTrip() {
        XCTAssertEqual(RGBA.hex("#424242").hexString, "#424242")
        XCTAssertEqual(RGBA.hex("5383EC").hexString, "#5383EC")
        XCTAssertEqual(RGBA.hex("#0000002E").hexString, "#0000002E")
        XCTAssertNil(RGBA(hex: "#12"))
        XCTAssertNil(RGBA(hex: "zzzzzz"))
    }

    func testMeasuredDarkTokens() {
        let p = KeyboardPalette.dark
        XCTAssertEqual(p.keyFill.hexString, "#424242")
        XCTAssertEqual(p.functionKeyFill.hexString, "#303030")
        XCTAssertEqual(p.accent.hexString, "#5383EC")
        XCTAssertTrue(p.background.isDark)
        XCTAssertFalse(KeyboardPalette.light.background.isDark)
    }

    func testThemeCodableRoundTrip() throws {
        let t = KeyboardTheme(id: "x", name: "X", palette: .tinted(.hex("#336699")), backgroundImage: "x.jpg", imageDim: 0.4, keyBorders: false, glass: true)
        let decoded = try JSONDecoder().decode(KeyboardTheme.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(decoded, t)
    }

    func testBuiltInIDsAreUnique() {
        XCTAssertEqual(Set(KeyboardTheme.builtIn.map(\.id)).count, KeyboardTheme.builtIn.count)
    }

    func testTintedPalettesKeepTextReadable() {
        for t in KeyboardTheme.builtIn {
            let keyLum = t.palette.keyFill.luminance, textLum = t.palette.keyText.luminance
            let contrast = (max(keyLum, textLum) + 0.05) / (min(keyLum, textLum) + 0.05)
            XCTAssertGreaterThan(contrast, 3, t.id)
        }
    }

    func testLightAndDarkSlotsAreIndependent() {
        let store = ThemeStore(defaults: UserDefaults(suiteName: "theme-\(UUID())")!, sharedContainer: nil)
        XCTAssertEqual(store.resolve(isDarkAppearance: false).id, "light")
        XCTAssertEqual(store.resolve(isDarkAppearance: true).id, "dark")
        var sel = store.selection
        sel.lightThemeID = "rose"
        sel.darkThemeID = "plum"
        store.selection = sel
        XCTAssertEqual(store.resolve(isDarkAppearance: false).id, "rose")
        XCTAssertEqual(store.resolve(isDarkAppearance: true).id, "plum")
        sel.followSystemAppearance = false
        store.selection = sel
        XCTAssertEqual(store.resolve(isDarkAppearance: true).id, "rose")
    }

    func testMissingCustomThemeFallsBackToSameAppearanceDefault() {
        let store = ThemeStore(defaults: UserDefaults(suiteName: "theme-\(UUID())")!, sharedContainer: nil)
        let custom = KeyboardTheme(id: "photo-1", name: "Photo", palette: .dark, backgroundImage: "p.jpg")
        store.upsert(custom)
        var sel = store.selection
        sel.darkThemeID = custom.id
        store.selection = sel
        XCTAssertEqual(store.resolve(isDarkAppearance: true).id, "photo-1")
        store.delete(id: custom.id)
        XCTAssertEqual(store.resolve(isDarkAppearance: true).id, "dark")
        XCTAssertTrue(store.customThemes.isEmpty)
    }
}

final class SystemBackgroundTests: XCTestCase {
    func testDefaultAndGlassThemesUseSystemBackgroundOnlyInMatchingAppearance() {
        XCTAssertTrue(KeyboardTheme.defaultDark.prefersSystemBackground(isDarkAppearance: true))
        XCTAssertTrue(KeyboardTheme.defaultLight.prefersSystemBackground(isDarkAppearance: false))
        XCTAssertFalse(KeyboardTheme.defaultDark.prefersSystemBackground(isDarkAppearance: false))
        let glassDark = KeyboardTheme.builtIn.first { $0.id == "glass-dark" }!
        XCTAssertTrue(glassDark.prefersSystemBackground(isDarkAppearance: true))
        let ocean = KeyboardTheme.builtIn.first { $0.id == "ocean" }!
        XCTAssertFalse(ocean.prefersSystemBackground(isDarkAppearance: true))
        let photo = KeyboardTheme(id: "p", name: "P", palette: .dark, backgroundImage: "p.jpg")
        XCTAssertFalse(photo.prefersSystemBackground(isDarkAppearance: true))
    }
}
