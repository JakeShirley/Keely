import Foundation

/// Locates a language's dictionary. The binary lexicon is compiled on the Mac
/// (Tools/dictgen + `klx-compile`) and shipped in the bundle, so loading is a
/// memory map: no on-device compile and no first-launch memory spike in the
/// keyboard extension.
public final class LexiconStore: @unchecked Sendable {
    public struct Resources: Sendable {
        public var lexicon: URL
        public var blocklist: URL?
        public init(lexicon: URL, blocklist: URL?) {
            self.lexicon = lexicon; self.blocklist = blocklist
        }
    }

    public let localeIdentifier: String
    public let resources: Resources

    public init(localeIdentifier: String, resources: Resources) {
        self.localeIdentifier = localeIdentifier
        self.resources = resources
    }

    /// Bundled data shipped with TextEngine.
    public static func bundledResources(localeIdentifier: String = "en_US") -> Resources? {
        guard let lexicon = Bundle.module.url(forResource: localeIdentifier, withExtension: "klx") else { return nil }
        return Resources(lexicon: lexicon,
                         blocklist: Bundle.module.url(forResource: "\(localeIdentifier).blocklist", withExtension: "txt"))
    }

    /// Maps the lexicon. Cheap, but call off the main thread anyway.
    public func load() throws -> Lexicon {
        try Lexicon(contentsOf: resources.lexicon)
    }

    public func loadBlocklist() -> Set<String> {
        guard let url = resources.blocklist, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Set(text.split(whereSeparator: \.isNewline).map { String($0).lowercased() })
    }
}
