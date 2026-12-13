import KeyboardCore
import SwiftUI
import Theming

enum HomeRoute: Hashable {
    case tryIt, themes, typing, layout, gestures, feedback, privacy, whatsNew, acknowledgements
}

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboardingCompleted") private var onboardingCompleted = false
    @AppStorage(OnboardingView.pageKey) private var onboardingPage = 0
    @State private var showOnboarding = false
    @State private var path: [HomeRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    statusRow
                    NavigationLink(value: HomeRoute.tryIt) {
                        IconLabel("Try it out", symbol: "square.and.pencil", color: .teal)
                    }
                    .accessibilityIdentifier("tryItOut")
                }

                if !model.isAppGroupAvailable {
                    Section {
                        IconLabel("Settings can't be shared", subtitle: Text("The App Group container is unavailable in this build. Check signing and the App Group entitlement."),
                                  symbol: "exclamationmark.triangle.fill", color: .red)
                    }
                }

                Section("Appearance") {
                    let theme = model.activeTheme(for: colorScheme)
                    Button { path.append(.themes) } label: {
                        ThemePreview(theme: theme, image: model.previewImage(for: theme))
                            .frame(height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    .accessibilityLabel("Theme preview: \(theme.name)")
                    NavigationLink(value: HomeRoute.themes) {
                        LabeledContent { Text(theme.name) } label: {
                            IconLabel("Themes", symbol: "paintpalette.fill", color: .purple)
                        }
                    }
                    .accessibilityIdentifier("themes")
                }

                Section("Keyboard") {
                    NavigationLink(value: HomeRoute.typing) { IconLabel("Typing", symbol: "textformat", color: .blue) }
                    NavigationLink(value: HomeRoute.layout) { IconLabel("Layout", symbol: "keyboard", color: .indigo) }
                    NavigationLink(value: HomeRoute.gestures) { IconLabel("Gestures", symbol: "hand.draw.fill", color: .orange) }
                    NavigationLink(value: HomeRoute.feedback) { IconLabel("Sound & Haptics", symbol: "speaker.wave.2.fill", color: .pink) }
                }

                Section {
                    NavigationLink(value: HomeRoute.privacy) { IconLabel("Privacy & Full Access", symbol: "hand.raised.fill", color: .blue) }
                    Button { showOnboarding = true } label: {
                        HStack {
                            IconLabel("Setup guide", symbol: "sparkles", color: .green)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    NavigationLink(value: HomeRoute.whatsNew) { IconLabel("What's new", symbol: "gift.fill", color: .indigo) }
                    NavigationLink(value: HomeRoute.acknowledgements) { IconLabel("Acknowledgements", symbol: "doc.text.fill", color: .gray) }
                } header: {
                    Text("About")
                } footer: {
                    Text(versionText).frame(maxWidth: .infinity).padding(.top, 16)
                }
            }
            .navigationTitle(model.displayName)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .tryIt: TryItScreen()
                case .themes: ThemesView()
                case .typing: TypingSettingsView()
                case .layout: LayoutSettingsView()
                case .gestures: GesturesSettingsView()
                case .feedback: FeedbackSettingsView()
                case .privacy: PrivacyView()
                case .whatsNew: ChangelogView()
                case .acknowledgements: AcknowledgementsView()
                }
            }
        }
        .onAppear(perform: presentOnboardingIfNeeded)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshKeyboardStatus()
                model.nearbyPlaces.refresh()
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView { tryIt in
                onboardingCompleted = true
                showOnboarding = false
                if tryIt { path = [.tryIt] }
            }
            .environmentObject(model)
        }
    }

    @ViewBuilder private var statusRow: some View {
        if model.isKeyboardEnabled {
            IconLabel("\(model.displayName) is ready", subtitle: Text("Tap and hold \(Image(systemName: "globe")) in any app to switch keyboards."),
                      symbol: "checkmark", color: .green)
                .padding(.vertical, 4)
        } else {
            Button { showOnboarding = true } label: {
                HStack {
                    IconLabel("Finish setting up", subtitle: Text("Add \(model.displayName) in Settings to start typing."),
                              symbol: "exclamationmark", color: .orange)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("finishSetup")
        }
    }

    private var versionText: String { "\(model.displayName) \(AppVersion.display)" }

    private func presentOnboardingIfNeeded() {
        if AppModel.launchArgument("-showOnboarding") {
            onboardingPage = 0
            showOnboarding = true
        } else if model.isKeyboardEnabled && onboardingPage == 0 {
            // Set up before the guide was ever started (an existing user, or a reinstall).
            onboardingCompleted = true
        } else if !onboardingCompleted && !AppModel.launchArgument("-skipOnboarding") {
            showOnboarding = true
        }
    }
}

/// Settings-style row label: a colored rounded-square icon, a title and an optional subtitle.
struct IconLabel: View {
    let title: String
    var subtitle: Text?
    let symbol: String
    let color: Color

    init(_ title: String, subtitle: Text? = nil, symbol: String, color: Color) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if let subtitle {
                    subtitle.font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Composer for trying the keyboard. Also the root screen for QA, UI tests
/// and demo recordings (`-focusTryIt`), so the typed text stays visible above the keyboard.
struct TryItScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""
    @FocusState private var focused: Bool

    private var tips: [String] {
        var tips: [String] = []
        if model.settings.spacebarCursor { tips.append("Drag the space bar to move the cursor") }
        tips.append("Hold a letter for accents")
        if model.settings.doubleSpacePeriod { tips.append("Double-tap space for a period") }
        if model.settings.swipeToDelete { tips.append("Swipe left on ⌫ to delete words") }
        return tips
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tips, id: \.self) { tip in
                        Text(tip)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.fill.tertiary, in: Capsule())
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 8)

            TextEditor(text: $text)
                .font(.title3)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Start typing…")
                            .font(.title3)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 17)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityIdentifier("tryIt")
        }
        .navigationTitle("Try it out")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !text.isEmpty {
                Button("Clear") { text = "" }
            }
        }
        .onAppear { focused = true }
    }
}

struct AcknowledgementsView: View {
    var body: some View {
        ScrollView {
            Text(Self.text)
                .font(.footnote.monospaced())
                .padding()
                .textSelection(.enabled)
        }
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }

    static var text: String {
        guard let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s
    }
}
