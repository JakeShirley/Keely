import SwiftUI

/// Release history bundled at build time (`Changelog.json`, written by
/// Tools/release/changelog.mjs), so it reads offline.
struct Changelog: Decodable {
    struct Release: Decodable, Identifiable {
        let version: String
        let date: String
        let url: URL
        let sections: [Section]
        var id: String { version }
    }

    struct Section: Decodable, Identifiable {
        let title: String
        let entries: [Entry]
        var id: String { title }
    }

    struct Entry: Decodable {
        let scope: String?
        let subject: String
        let commit: String
    }

    let repositoryURL: URL
    let releases: [Release]

    static let bundled: Changelog? = {
        guard let url = Bundle.main.url(forResource: "Changelog", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Changelog.self, from: data)
    }()
}

enum AppVersion {
    static var marketing: String { info("CFBundleShortVersionString") }
    static var build: String { info("CFBundleVersion") }
    static var display: String { "\(marketing) (\(build))" }

    private static func info(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}

struct ChangelogView: View {
    private let changelog = Changelog.bundled
    private static let fallbackRepository = URL(string: "https://github.com/JakeShirley/Keely")!

    var body: some View {
        List {
            Section {
                LabeledContent("Installed version", value: AppVersion.marketing)
            }

            if let releases = changelog?.releases, !releases.isEmpty {
                ForEach(releases) { release in
                    Section {
                        ForEach(release.sections) { section in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(section.title).font(.subheadline.bold())
                                ForEach(Array(section.entries.enumerated()), id: \.offset) { _, entry in
                                    EntryRow(entry: entry)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        Link(destination: release.url) {
                            Label("View release on GitHub", systemImage: "arrow.up.right.square")
                        }
                    } header: {
                        ReleaseHeader(release: release, isInstalled: release.version == AppVersion.marketing)
                    }
                }
            } else {
                Text("Release notes aren't included in this build.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Link(destination: (changelog?.repositoryURL ?? Self.fallbackRepository).appending(path: "releases")) {
                    Label("All releases on GitHub", systemImage: "arrow.up.right.square")
                }
            }
        }
        .navigationTitle("What's new")
    }
}

private struct ReleaseHeader: View {
    let release: Changelog.Release
    let isInstalled: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(release.version).font(.headline)
            if isInstalled {
                Text("Installed")
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.tint.opacity(0.2)))
            }
            Spacer()
            Text(Self.format(release.date))
        }
        .accessibilityElement(children: .combine)
    }

    /// `date` is `YYYY-MM-DD`; show it in the user's locale without shifting the day.
    static func format(_ date: String) -> String {
        guard let parsed = try? Date(date, strategy: .iso8601.year().month().day()) else { return date }
        return parsed.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }
}

private struct EntryRow: View {
    let entry: Changelog.Entry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            if let scope = entry.scope {
                Text("\(Text(verbatim: "\(scope):").bold()) \(entry.subject)")
            } else {
                Text(entry.subject)
            }
        }
        .font(.callout)
    }
}
