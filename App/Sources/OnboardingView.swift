import KeyboardCore
import SwiftUI
import Theming

/// Paged first-run guide: welcome → add the keyboard → switch to it.
/// Advances on its own when it notices the keyboard was enabled in Settings.
/// The page is persisted because iOS often terminates the app while the user
/// adds the keyboard in Settings; the guide then resumes where it left off.
struct OnboardingView: View {
    static let pageKey = "onboardingPage"

    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    /// Called with `true` when the user chose to try the keyboard.
    let onFinish: (_ tryIt: Bool) -> Void
    @AppStorage(OnboardingView.pageKey) private var page = 0
    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { onFinish(false) }
                    .opacity(page < pageCount - 1 ? 1 : 0)
                    .disabled(page == pageCount - 1)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .frame(height: 44)

            TabView(selection: $page) {
                welcomePage.tag(0)
                addKeyboardPage.tag(1)
                switchPage.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            PageDots(count: pageCount, current: page)
                .padding(.bottom, 20)

            VStack(spacing: 4) {
                primaryButton
                secondaryButton
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .animation(.snappy, value: page)
        .animation(.snappy, value: model.isKeyboardEnabled)
        .background {
            RadialGradient(colors: [Color.accentColor.opacity(0.28), .clear], center: .top, startRadius: 0, endRadius: 520)
                .ignoresSafeArea()
        }
        .onChange(of: model.isKeyboardEnabled, initial: true) { _, enabled in
            if enabled && page == 1 { page = 2 }
        }
        // Reset once the cover is gone so the next visit starts at the welcome page.
        .onDisappear { page = 0 }
    }

    // MARK: Buttons

    @ViewBuilder private var primaryButton: some View {
        switch page {
        case 1 where !model.isKeyboardEnabled:
            wideButton("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case pageCount - 1:
            wideButton("Try it out") { onFinish(true) }
        default:
            wideButton("Continue") { page += 1 }
        }
    }

    @ViewBuilder private var secondaryButton: some View {
        Group {
            if page == pageCount - 1 {
                Button("Done") { onFinish(false) }
            } else if page == 1 && !model.isKeyboardEnabled {
                Button("I've added it") { page += 1 }
            } else {
                Button(" ") {}.hidden()
            }
        }
        .frame(height: 44)
    }

    private func wideButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    // MARK: Pages

    private var welcomePage: some View {
        let theme = model.activeTheme(for: colorScheme)
        return OnboardingPage(
            badge: nil,
            title: "Welcome to \(model.displayName)",
            message: "A fast, private keyboard with smart corrections, emoji, GIFs and themes. Setup takes less than a minute."
        ) {
            ThemePreview(theme: theme, image: model.previewImage(for: theme))
                .frame(width: 280, height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
        }
    }

    private var addKeyboardPage: some View {
        OnboardingPage(
            badge: model.isKeyboardEnabled
                ? .init(text: "\(model.displayName) is on", symbol: "checkmark.circle.fill", color: .green)
                : .init(text: "Step 1 of 2", symbol: nil, color: .orange),
            title: "Add \(model.displayName) to your keyboards",
            message: "Tap **Open Settings**, then **Keyboards**, and turn on **\(model.displayName)**. We'll notice when you're back."
        ) {
            MockSettingsCard(appName: model.displayName, enabled: model.isKeyboardEnabled)
        }
    }

    private var switchPage: some View {
        OnboardingPage(
            badge: .init(text: "Step 2 of 2", symbol: nil, color: .orange),
            title: "Switch to \(model.displayName)",
            message: "In any app, tap and hold \(Image(systemName: "globe")) on the keyboard and choose **\(model.displayName)**."
        ) {
            MockGlobeMenu(appName: model.displayName)
        }
    }
}

private struct OnboardingPage<Art: View>: View {
    struct Badge {
        let text: String
        let symbol: String?
        let color: Color
    }

    let badge: Badge?
    let title: String
    let message: LocalizedStringKey
    @ViewBuilder let art: Art

    // Scrolls when large Dynamic Type or a short screen makes the page taller than the pager.
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content.frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 16)
            art.frame(maxWidth: .infinity)
            Spacer(minLength: 24)
            if let badge {
                Label {
                    Text(badge.text)
                } icon: {
                    if let symbol = badge.symbol { Image(systemName: symbol) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(badge.color)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(badge.color.opacity(0.15), in: Capsule())
                .padding(.bottom, 12)
            }
            Text(title)
                .font(.largeTitle.bold())
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
    }
}

private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0 ..< count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
                    .frame(width: i == current ? 20 : 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Illustration of the app's Keyboards page in Settings.
private struct MockSettingsCard: View {
    let appName: String
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").fontWeight(.semibold)
                Text(appName)
            }
            .font(.subheadline)
            .foregroundStyle(.tint)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Text("KEYBOARDS")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)

            VStack(spacing: 0) {
                row(appName, isOn: true, highlighted: !enabled)
                Divider().padding(.leading, 16)
                row("Allow Full Access", isOn: false, highlighted: false)
            }
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .frame(width: 280)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 24, y: 12)
        .accessibilityHidden(true)
    }

    private func row(_ title: String, isOn: Bool, highlighted: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Capsule()
                .fill(isOn ? Color.green : Color(.systemFill))
                .frame(width: 44, height: 26)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2)
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay {
            if highlighted {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.tint, lineWidth: 2)
            }
        }
    }
}

/// Illustration of the globe-key keyboard picker.
private struct MockGlobeMenu: View {
    let appName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                menuItem("English (US)", selected: false)
                Divider()
                menuItem(appName, selected: true)
                Divider()
                menuItem("Emoji", selected: false)
            }
            .frame(width: 200)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 16, y: 8)

            HStack(spacing: 6) {
                key(Text("123"))
                key(Image(systemName: "globe")).overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.tint, lineWidth: 2)
                }
                key(Text("space"), width: 130)
                key(Image(systemName: "return"))
            }
        }
        .padding(14)
        .background(Color(.systemGray5), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityHidden(true)
    }

    private func menuItem(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            if selected { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(.tint) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(selected ? Color.accentColor.opacity(0.12) : .clear)
    }

    private func key(_ content: some View, width: CGFloat = 44) -> some View {
        content
            .font(.subheadline)
            .frame(minWidth: width, minHeight: 42)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
