import KeyboardCore
import SwiftUI

struct TypingSettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmClear = false
    @State private var cleared = false

    var body: some View {
        Form {
            Section("Corrections") {
                Toggle("Auto-correction", isOn: $model.settings.autocorrect)
                Toggle("Auto-capitalization", isOn: $model.settings.autoCapitalization)
                Toggle("Double-space types a period", isOn: $model.settings.doubleSpacePeriod)
                Toggle("Enable caps lock", isOn: $model.settings.capsLock)
            }
            Section("Suggestions") {
                Toggle("Show suggestion strip", isOn: $model.settings.showSuggestions)
                Toggle("Emoji suggestions", isOn: $model.settings.emojiSuggestions)
                Toggle("Space after suggestion", isOn: $model.settings.spaceAfterSuggestion)
                Toggle("Block offensive words", isOn: $model.settings.blockOffensiveWords)
            }
            Section {
                Toggle("Nearby place names", isOn: $model.settings.nearbyPlaceNames)
                if model.settings.nearbyPlaceNames {
                    NearbyPlacesStatusRow(updater: model.nearbyPlaces)
                }
            } header: {
                Text("Places")
            } footer: {
                Text("Town, river and mountain names across the US are always included. This also favors the ones around you, using your approximate location. With location access set to Always, the list updates in the background as you travel. The keyboard only receives the list of names.")
            }
            Section {
                Button("Clear my dictionary", role: .destructive) { confirmClear = true }
            } header: {
                Text("Learned words")
            } footer: {
                Text(cleared
                    ? "Your learned words will be cleared the next time the keyboard opens."
                    : "Words the keyboard learns stay on this device.")
            }
        }
        .navigationTitle("Typing")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Clear all learned words, recent emoji and recent GIFs?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                model.clearDictionary()
                cleared = true
            }
        }
    }
}

private struct NearbyPlacesStatusRow: View {
    @ObservedObject var updater: NearbyPlacesUpdater
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch updater.status {
        case .off:
            EmptyView()
        case .needsPermission:
            Text("Waiting for location permission…").foregroundStyle(.secondary)
        case .denied:
            Button("Allow location access in Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .locating:
            HStack {
                Text("Finding places near you…").foregroundStyle(.secondary)
                Spacer()
                ProgressView()
            }
        case let .updated(count, at):
            Button {
                updater.refresh(force: true)
            } label: {
                LabeledContent("\(count) names near you") {
                    Text("Updated \(at, format: .relative(presentation: .named))")
                }
            }
            .foregroundStyle(.primary)
            if !updater.updatesInBackground {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Updates only when you open the app.").foregroundStyle(.secondary)
                    Button("Allow Always in Settings to update in the background") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        case .failed:
            Button("Couldn't find your location. Try again") { updater.refresh(force: true) }
        }
    }
}

struct LayoutSettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Number row", isOn: $model.settings.numberRow)
                Toggle("Character preview on key press", isOn: $model.settings.characterPreview)
            }
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Long-press delay", value: "\(Int(model.settings.longPressDelay * 1000)) ms")
                    Slider(value: $model.settings.longPressDelay, in: 0.2 ... 0.6, step: 0.05) {
                        Text("Long-press delay")
                    } minimumValueLabel: {
                        Image(systemName: "hare")
                    } maximumValueLabel: {
                        Image(systemName: "tortoise")
                    }
                }
            } footer: {
                Text("How long to hold a key before accents and alternate characters appear.")
            }
        }
        .navigationTitle("Layout")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GesturesSettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Space bar moves the cursor", isOn: $model.settings.spacebarCursor)
            } footer: {
                Text("Drag left or right on the space bar to move the text cursor.")
            }
            Section {
                Toggle("Swipe left on backspace deletes words", isOn: $model.settings.swipeToDelete)
            } footer: {
                Text("Swipe left from the backspace key to delete whole words at a time.")
            }
        }
        .navigationTitle("Gestures")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct FeedbackSettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Sound on key press", isOn: $model.settings.keySound)
                Toggle("Haptic feedback on key press", isOn: $model.settings.haptics)
            } footer: {
                Text("Haptics may need Full Access on some iOS versions. Key sounds follow the ring/silent switch.")
            }
        }
        .navigationTitle("Sound & Haptics")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Label("Everything you type is processed on your device.", systemImage: "iphone")
                Label("Learned words stay in the keyboard's own storage, and you can clear them in Typing settings.", systemImage: "internaldrive")
                Label("Nearby place names (off by default) use your approximate location, in the app or in the background with Always access. The keyboard never gets your location, just a list of names.", systemImage: "location")
                Label("No analytics, no advertising SDK and no account.", systemImage: "eye.slash")
            } header: {
                Text("On your device")
            }

            Section {
                Text("Typing, autocorrect, predictions, emoji, emoticons, themes and settings all work **without** Full Access.")
            } header: {
                Text("Full Access")
            }
            Section("What Full Access enables") {
                Label("Searching GIFs (needs network)", systemImage: "network")
                Label("Copying a GIF so you can paste it", systemImage: "doc.on.clipboard")
                Label("Haptic feedback on some iOS versions", systemImage: "iphone.radiowaves.left.and.right")
            }
            Section {
                Label("Sending what you type anywhere", systemImage: "xmark.shield")
                Label("Analytics or advertising", systemImage: "xmark.shield")
            } header: {
                Text("What it is never used for")
            } footer: {
                Text("With Full Access on, the keyboard makes network requests only when you open the GIF panel. They contain your GIF search terms and go to the GIF provider (GIPHY). No typed text is ever sent.")
            }
            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Open Settings", systemImage: "gear")
                }
            } footer: {
                Text("In \(AppIdentity.displayName)'s settings, tap Keyboards and turn on Allow Full Access.")
            }
        }
        .navigationTitle("Privacy & Full Access")
        .navigationBarTitleDisplayMode(.inline)
    }
}
