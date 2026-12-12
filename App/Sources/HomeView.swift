import KeyboardCore
import SwiftUI
import Theming

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var tryText = ""
    @FocusState private var tryFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Set up \(model.displayName)").font(.title2.bold())
                        SetupStep(number: 1, text: "Open **Settings › General › Keyboard › Keyboards**.")
                        SetupStep(number: 2, text: "Tap **Add New Keyboard…** and choose **\(model.displayName)**.")
                        SetupStep(number: 3, text: "In any app, tap and hold \(Image(systemName: "globe")) and pick \(model.displayName).")
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            Label("Open Settings", systemImage: "gear")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 6)
                }

                Section("Try it") {
                    TextField("Type here to test the keyboard", text: $tryText, axis: .vertical)
                        .lineLimit(3 ... 6)
                        .focused($tryFocused)
                        .accessibilityIdentifier("tryIt")
                }

                Section {
                    NavigationLink { SettingsView() } label: { Label("Keyboard settings", systemImage: "keyboard") }
                    NavigationLink { ThemesView() } label: { Label("Themes", systemImage: "paintpalette") }
                    NavigationLink { FullAccessView() } label: { Label("Full Access", systemImage: "lock.open") }
                    NavigationLink { PrivacyView() } label: { Label("Privacy", systemImage: "hand.raised") }
                    NavigationLink { ChangelogView() } label: { Label("What's new", systemImage: "sparkles") }
                    NavigationLink { AcknowledgementsView() } label: { Label("Acknowledgements", systemImage: "doc.text") }
                } footer: {
                    Text("Version \(AppVersion.display)")
                }

                Section {
                    if !model.isAppGroupAvailable {
                        Text("App Group container unavailable. Settings can't be shared with the keyboard in this build (check signing and the App Group entitlement).")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(model.displayName)
            .scrollDismissesKeyboard(.immediately)
        }
    }
}

/// Full-screen composer used by QA, UI tests and demo recordings
/// (`-focusTryIt`): the typed text stays visible above the keyboard.
struct TryItScreen: View {
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.title3)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal)
                .accessibilityIdentifier("tryIt")
                .navigationTitle("Try it")
                .onAppear { focused = true }
        }
    }
}

private struct SetupStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.footnote.bold())
                .frame(width: 22, height: 22)
                .background(Circle().fill(.tint.opacity(0.2)))
            Text(text)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmClear = false
    @State private var cleared = false

    var body: some View {
        Form {
            Section("Typing") {
                Toggle("Auto-correction", isOn: $model.settings.autocorrect)
                Toggle("Auto-capitalization", isOn: $model.settings.autoCapitalization)
                Toggle("Show suggestion strip", isOn: $model.settings.showSuggestions)
                Toggle("Emoji suggestions", isOn: $model.settings.emojiSuggestions)
                Toggle("Block offensive words", isOn: $model.settings.blockOffensiveWords)
                Toggle("Double-space types a period", isOn: $model.settings.doubleSpacePeriod)
                Toggle("Enable caps lock", isOn: $model.settings.capsLock)
            }
            Section("Layout") {
                Toggle("Number row", isOn: $model.settings.numberRow)
                Toggle("Character preview on key press", isOn: $model.settings.characterPreview)
                VStack(alignment: .leading) {
                    Text("Long-press delay: \(Int(model.settings.longPressDelay * 1000)) ms")
                    Slider(value: $model.settings.longPressDelay, in: 0.2 ... 0.6, step: 0.05)
                }
            }
            Section("Gestures") {
                Toggle("Spacebar moves the cursor", isOn: $model.settings.spacebarCursor)
                Toggle("Swipe left on backspace deletes words", isOn: $model.settings.swipeToDelete)
            }
            Section {
                Toggle("Sound on key press", isOn: $model.settings.keySound)
                Toggle("Haptic feedback on key press", isOn: $model.settings.haptics)
            } header: {
                Text("Feedback")
            } footer: {
                Text("Haptics may need Full Access on some iOS versions. Key sounds follow the ring/silent switch.")
            }
            Section {
                Button("Clear my dictionary", role: .destructive) { confirmClear = true }
                if cleared { Text("Your learned words will be cleared the next time the keyboard opens.").font(.footnote) }
            } footer: {
                Text("Words the keyboard learns stay on this device.")
            }
        }
        .navigationTitle("Keyboard settings")
        .confirmationDialog("Clear all learned words, recent emoji and recent GIFs?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                model.clearDictionary()
                cleared = true
            }
        }
    }
}

struct FullAccessView: View {
    var body: some View {
        List {
            Section {
                Text("Typing, autocorrect, predictions, emoji, emoticons, themes and settings all work **without** Full Access.")
            }
            Section("What Full Access enables") {
                Label("Searching GIFs (needs network)", systemImage: "network")
                Label("Copying a GIF so you can paste it (needs the pasteboard)", systemImage: "doc.on.clipboard")
                Label("Haptic feedback on some iOS versions", systemImage: "iphone.radiowaves.left.and.right")
            }
            Section("What it is never used for") {
                Label("Sending what you type anywhere", systemImage: "xmark.shield")
                Label("Analytics or advertising", systemImage: "xmark.shield")
            }
            Section("Turn it on") {
                Text("Settings › General › Keyboard › Keyboards › \(AppIdentity.displayName) › Allow Full Access")
            }
        }
        .navigationTitle("Full Access")
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Text("Everything you type is processed on your device. The keyboard learns new words into a dictionary stored only in the keyboard's own container, and you can clear it at any time in Keyboard settings.")
            Text("The keyboard makes network requests only when you open the GIF panel, and only with Full Access turned on. Those requests contain your GIF search terms and go to the GIF provider (GIPHY). No typed text is ever sent.")
            Text("There is no analytics, no advertising SDK and no account.")
        }
        .navigationTitle("Privacy")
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
    }

    static var text: String {
        guard let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s
    }
}
