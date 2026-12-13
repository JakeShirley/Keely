import Foundation
import TextEngine

/// User-facing keyboard preferences. Defaults mirror the reference keyboard
/// (everything on) except the number row, which is off by default.
///
/// Settings are written **only by the container app** into the App Group,
/// and the keyboard only reads them. Reads work without Full Access, so
/// settings always apply (unlike the reference keyboard's "settings don't
/// save" bug).
public struct KeyboardSettings: Codable, Equatable, Sendable {
    public var autocorrect = true
    public var autoCapitalization = true
    public var showSuggestions = true
    public var emojiSuggestions = true
    public var blockOffensiveWords = true
    /// Add a space after a word or emoji picked from the suggestion strip.
    public var spaceAfterSuggestion = true
    public var characterPreview = true
    public var capsLock = true
    public var doubleSpacePeriod = true
    public var numberRow = false
    public var keySound = false
    public var haptics = true
    public var spacebarCursor = true
    public var swipeToDelete = true
    /// Boost place names near the user. The app reads the location; the
    /// keyboard only gets the list of names (`SettingsStore.nearbyPlaces`).
    public var nearbyPlaceNames = false
    /// Long-press delay in seconds.
    public var longPressDelay: Double = 0.30
    public var languages: [String] = ["en_US"]

    public init() {}

    // Decode tolerantly so new settings never wipe old ones.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = KeyboardSettings()
        autocorrect = try c.decodeIfPresent(Bool.self, forKey: .autocorrect) ?? d.autocorrect
        autoCapitalization = try c.decodeIfPresent(Bool.self, forKey: .autoCapitalization) ?? d.autoCapitalization
        showSuggestions = try c.decodeIfPresent(Bool.self, forKey: .showSuggestions) ?? d.showSuggestions
        emojiSuggestions = try c.decodeIfPresent(Bool.self, forKey: .emojiSuggestions) ?? d.emojiSuggestions
        blockOffensiveWords = try c.decodeIfPresent(Bool.self, forKey: .blockOffensiveWords) ?? d.blockOffensiveWords
        spaceAfterSuggestion = try c.decodeIfPresent(Bool.self, forKey: .spaceAfterSuggestion) ?? d.spaceAfterSuggestion
        characterPreview = try c.decodeIfPresent(Bool.self, forKey: .characterPreview) ?? d.characterPreview
        capsLock = try c.decodeIfPresent(Bool.self, forKey: .capsLock) ?? d.capsLock
        doubleSpacePeriod = try c.decodeIfPresent(Bool.self, forKey: .doubleSpacePeriod) ?? d.doubleSpacePeriod
        numberRow = try c.decodeIfPresent(Bool.self, forKey: .numberRow) ?? d.numberRow
        keySound = try c.decodeIfPresent(Bool.self, forKey: .keySound) ?? d.keySound
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? d.haptics
        spacebarCursor = try c.decodeIfPresent(Bool.self, forKey: .spacebarCursor) ?? d.spacebarCursor
        swipeToDelete = try c.decodeIfPresent(Bool.self, forKey: .swipeToDelete) ?? d.swipeToDelete
        nearbyPlaceNames = try c.decodeIfPresent(Bool.self, forKey: .nearbyPlaceNames) ?? d.nearbyPlaceNames
        longPressDelay = try c.decodeIfPresent(Double.self, forKey: .longPressDelay) ?? d.longPressDelay
        languages = try c.decodeIfPresent([String].self, forKey: .languages) ?? d.languages
    }
}

/// App Group backed storage shared by the container app and the keyboard.
public final class SettingsStore {
    public static let settingsKey = "keyboard.settings.v1"
    public static let clearDictionaryKey = "keyboard.clearDictionaryGeneration"
    public static let nearbyPlacesKey = "keyboard.nearbyPlaces.v1"

    public let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    /// `nil` if the App Group is not configured (e.g. unit tests).
    public convenience init?(appGroup: String) {
        guard let d = UserDefaults(suiteName: appGroup) else { return nil }
        self.init(defaults: d)
    }

    public func load() -> KeyboardSettings {
        guard let data = defaults.data(forKey: Self.settingsKey),
              let s = try? JSONDecoder().decode(KeyboardSettings.self, from: data) else { return KeyboardSettings() }
        return s
    }

    /// Container app only. Extensions without Full Access cannot write here.
    public func save(_ settings: KeyboardSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.settingsKey) }
    }

    /// Place names near the user, ranked by the container app.
    public var nearbyPlaces: NearbyPlaces {
        guard let data = defaults.data(forKey: Self.nearbyPlacesKey),
              let places = try? JSONDecoder().decode(NearbyPlaces.self, from: data) else { return .empty }
        return places
    }

    /// Container app only.
    public func saveNearbyPlaces(_ places: NearbyPlaces) {
        if places.places.isEmpty {
            defaults.removeObject(forKey: Self.nearbyPlacesKey)
        } else if let data = try? JSONEncoder().encode(places) {
            defaults.set(data, forKey: Self.nearbyPlacesKey)
        }
    }

    /// Incremented by the app's "Clear my dictionary". The keyboard compares it
    /// with the generation it last applied and wipes its local personal dictionary.
    public var clearDictionaryGeneration: Int { defaults.integer(forKey: Self.clearDictionaryKey) }

    public func requestDictionaryClear() {
        defaults.set(clearDictionaryGeneration + 1, forKey: Self.clearDictionaryKey)
    }
}

/// Shared identifiers. Rename the product in `Config/Branding.xcconfig`; these
/// are read from Info.plist at runtime so code never hardcodes the name.
public enum AppIdentity {
    public static var appGroup: String {
        Bundle.main.object(forInfoDictionaryKey: "KeyboardAppGroup") as? String ?? "group.com.example.keyboard"
    }

    public static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "KeyboardProductName") as? String ?? "Keyboard"
    }

    public static var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }
}
