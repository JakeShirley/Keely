import KeyboardCore
import SwiftUI
import TextEngine
import Theming

@main
struct ContainerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if AppModel.launchArgument("-focusTryIt") {
                    NavigationStack { TryItScreen() }
                } else {
                    HomeView()
                }
            }
            .environmentObject(model)
            .tint(Color(red: 0x53 / 255, green: 0x83 / 255, blue: 0xEC / 255))
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Also runs when iOS relaunches the app in the background for a
        // significant location change, before (or without) any UI.
        MainActor.assumeIsolated { NearbyPlacesUpdater.shared.start() }
        return true
    }
}

/// Single writer of everything the keyboard reads from the App Group.
@MainActor
final class AppModel: ObservableObject {
    let settingsStore: SettingsStore?
    let themeStore: ThemeStore?
    let nearbyPlaces: NearbyPlacesUpdater
    @Published var settings: KeyboardSettings {
        didSet {
            settingsStore?.save(settings)
            if settings.nearbyPlaceNames != oldValue.nearbyPlaceNames { nearbyPlaces.setEnabled(settings.nearbyPlaceNames) }
        }
    }
    @Published var selection: ThemeSelection { didSet { themeStore?.selection = selection } }
    @Published var customThemes: [KeyboardTheme] = []
    @Published private(set) var isKeyboardEnabled = false

    var displayName: String { AppIdentity.displayName }
    var isAppGroupAvailable: Bool { settingsStore != nil && AppIdentity.sharedContainerURL != nil }

    static func launchArgument(_ name: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(name)
    }

    init() {
        let store = SettingsStore(appGroup: AppIdentity.appGroup)
        settingsStore = store
        themeStore = store.map { ThemeStore(defaults: $0.defaults, sharedContainer: AppIdentity.sharedContainerURL) }
        settings = store?.load() ?? KeyboardSettings()
        selection = themeStore?.selection ?? ThemeSelection()
        customThemes = themeStore?.customThemes ?? []
        nearbyPlaces = .shared
        refreshKeyboardStatus()
        // QA/UI tests: start the keyboard with an empty personal dictionary.
        if Self.launchArgument("-resetKeyboardData") { clearDictionary() }
    }

    // MARK: Keyboard status

    /// Bundle ID of the embedded keyboard extension.
    private static let keyboardBundleID: String? = {
        guard let plugins = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil)
        else { return nil }
        return items.lazy.filter { $0.pathExtension == "appex" }.compactMap { Bundle(url: $0)?.bundleIdentifier }.first
    }()

    /// Whether the user has added the keyboard in Settings. Reads the system's
    /// `AppleKeyboards` list, which the app sees through the global domain.
    func refreshKeyboardStatus() {
        guard let id = Self.keyboardBundleID else { return }
        let enabled = (UserDefaults.standard.array(forKey: "AppleKeyboards") as? [String] ?? []).contains(id)
        if enabled != isKeyboardEnabled { isKeyboardEnabled = enabled }
    }

    // MARK: Themes

    var allThemes: [KeyboardTheme] { KeyboardTheme.builtIn + customThemes }

    func theme(id: String) -> KeyboardTheme {
        allThemes.first { $0.id == id } ?? .defaultLight
    }

    /// The theme the keyboard shows in the given appearance, with the same
    /// per-appearance fallback as `ThemeStore.resolve(isDarkAppearance:)`.
    func activeTheme(for scheme: ColorScheme) -> KeyboardTheme {
        let dark = selection.followSystemAppearance && scheme == .dark
        let id = dark ? selection.darkThemeID : selection.lightThemeID
        return allThemes.first { $0.id == id } ?? (dark ? .defaultDark : .defaultLight)
    }

    func previewImage(for theme: KeyboardTheme) -> UIImage? {
        guard let url = themeStore?.imageURL(for: theme) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    func clearDictionary() {
        settingsStore?.requestDictionaryClear()
    }

    func saveCustom(_ theme: KeyboardTheme) {
        themeStore?.upsert(theme)
        customThemes = themeStore?.customThemes ?? []
    }

    func deleteCustom(_ theme: KeyboardTheme) {
        themeStore?.delete(id: theme.id)
        customThemes = themeStore?.customThemes ?? []
        selection = themeStore?.selection ?? ThemeSelection()
    }
}
