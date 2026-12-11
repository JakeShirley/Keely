import Foundation

public enum EmojiCategory: String, CaseIterable, Sendable {
    case recents, smileys, nature, food, activity, travel, objects, symbols, flags

    /// SF Symbol for the category bar (matches the reference icons).
    public var symbolName: String {
        switch self {
        case .recents: return "clock"
        case .smileys: return "face.smiling"
        case .nature: return "leaf"
        case .food: return "fork.knife"
        case .activity: return "basketball"
        case .travel: return "car"
        case .objects: return "lightbulb"
        case .symbols: return "heart"
        case .flags: return "flag"
        }
    }

    public var title: String {
        switch self {
        case .recents: return "Recently used"
        case .smileys: return "Smileys & people"
        case .nature: return "Animals & nature"
        case .food: return "Food & drink"
        case .activity: return "Activity"
        case .travel: return "Travel & places"
        case .objects: return "Objects"
        case .symbols: return "Symbols"
        case .flags: return "Flags"
        }
    }
}

public struct Emoji: Hashable, Sendable {
    public var value: String
    public var name: String
    public var keywords: [String]
    public var supportsSkinTones: Bool
    public var category: EmojiCategory

    public init(value: String, name: String, keywords: [String], supportsSkinTones: Bool, category: EmojiCategory) {
        self.value = value; self.name = name; self.keywords = keywords; self.supportsSkinTones = supportsSkinTones; self.category = category
    }
}

public enum SkinTone: Int, CaseIterable, Codable, Sendable {
    case none = 0, light, mediumLight, medium, mediumDark, dark

    public var modifier: Unicode.Scalar? {
        switch self {
        case .none: return nil
        case .light: return "\u{1F3FB}"
        case .mediumLight: return "\u{1F3FC}"
        case .medium: return "\u{1F3FD}"
        case .mediumDark: return "\u{1F3FE}"
        case .dark: return "\u{1F3FF}"
        }
    }

    /// Applies the modifier after the emoji's first scalar, dropping a
    /// following U+FE0F (a modifier already makes it emoji presentation).
    public func apply(to emoji: String) -> String {
        guard let modifier else { return emoji }
        var scalars = Array(emoji.unicodeScalars)
        guard !scalars.isEmpty else { return emoji }
        if scalars.count > 1, scalars[1] == "\u{FE0F}" { scalars.remove(at: 1) }
        scalars.insert(modifier, at: 1)
        var s = String.UnicodeScalarView()
        s.append(contentsOf: scalars)
        return String(s)
    }
}

/// Emoji data from Unicode emoji-test + CLDR annotations (see Tools/emojigen).
/// Loaded lazily the first time the panel or suggestions need it.
public final class EmojiStore: @unchecked Sendable {
    public private(set) var all: [Emoji] = []
    private var byCategory: [EmojiCategory: [Emoji]] = [:]
    private var byWord: [String: Emoji] = [:]
    /// Lowercased ISO region code -> flag ("gb" -> 🇬🇧), derived from the
    /// flag's regional indicator letters.
    private var byRegionCode: [String: Emoji] = [:]

    public init(tsv: String) {
        parse(tsv)
    }

    public static func bundled() -> EmojiStore? {
        guard let url = Bundle.module.url(forResource: "emoji_en", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return EmojiStore(tsv: text)
    }

    private func parse(_ tsv: String) {
        var out: [Emoji] = []
        out.reserveCapacity(2000)
        for line in tsv.split(separator: "\n", omittingEmptySubsequences: true) {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard cols.count >= 5, let cat = EmojiCategory(rawValue: String(cols[0])) else { continue }
            var keywords = cols[3].isEmpty ? [] : cols[3].split(separator: "|").map { String($0).lowercased() }
            let value = String(cols[1])
            if let code = Self.regionCode(of: value) {
                keywords.append(code)
                keywords += Self.regionAliases[code] ?? []
            }
            out.append(Emoji(value: value, name: String(cols[2]).lowercased(), keywords: keywords,
                             supportsSkinTones: cols[4] == "1", category: cat))
        }
        all = out
        for e in out { if let code = Self.regionCode(of: e.value) { byRegionCode[code] = e } }
        byCategory = Dictionary(grouping: out, by: \.category)
        // Suggestion index: exact name first (e.g. "pizza"), then single-word
        // keywords in data order. Generic words like "face" are skipped.
        let generic: Set<String> = ["face", "hand", "person", "man", "woman", "sign", "symbol", "button", "mark", "flag", "the", "and", "with", "of"]
        for e in out where byWord[e.name] == nil && !e.name.contains(" ") {
            byWord[e.name] = e
        }
        for e in out {
            for k in e.keywords where !k.contains(" ") && !generic.contains(k) && k.count >= 3 && byWord[k] == nil {
                byWord[k] = e
            }
        }
        for (word, value) in Self.preferredSuggestions {
            if let e = out.first(where: { $0.value == value }) { byWord[word] = e }
        }
    }

    /// Hand-picked defaults where the first CLDR match is not the obvious one.
    static let preferredSuggestions: [String: String] = [
        "love": "❤️", "lol": "😂", "haha": "😂", "happy": "😊", "sad": "😢", "laugh": "😂", "cry": "😭",
        "yes": "👍", "ok": "👌", "okay": "👌", "thanks": "🙏", "thank": "🙏", "please": "🙏", "party": "🎉",
        "birthday": "🎂", "fire": "🔥", "cool": "😎", "kiss": "😘", "heart": "❤️", "smile": "😊", "wow": "😮",
        "angry": "😠", "sleep": "😴", "tired": "😴", "dog": "🐶", "cat": "🐱", "coffee": "☕", "beer": "🍺",
    ]

    /// Everyday names that CLDR doesn't list as keywords.
    static let regionAliases: [String: [String]] = [
        "gb": ["uk", "britain", "great britain", "british"],
        "us": ["usa", "america", "american"],
        "ae": ["uae"],
        "kr": ["korea"],
        "nl": ["holland"],
        "cz": ["czechia"],
        "ch": ["swiss"],
        "eu": ["europe"],
    ]

    /// "gb" for 🇬🇧: the two regional indicator symbols spell the ISO code.
    static func regionCode(of emoji: String) -> String? {
        let scalars = Array(emoji.unicodeScalars)
        guard scalars.count == 2 else { return nil }
        var code = ""
        for sc in scalars {
            guard (0x1F1E6 ... 0x1F1FF).contains(sc.value), let letter = Unicode.Scalar(sc.value - 0x1F1E6 + 0x61) else { return nil }
            code.unicodeScalars.append(letter)
        }
        return code
    }

    public func emojis(in category: EmojiCategory) -> [Emoji] { byCategory[category] ?? [] }

    public func emoji(for value: String) -> Emoji? { all.first { $0.value == value } }

    /// Emoji suggestion for a typed word, or nil.
    public func suggestion(for word: String) -> String? {
        guard word.count >= 2 else { return nil }
        return byWord[word.lowercased()]?.value
    }

    /// Offline search over CLDR names and keywords, best matches first.
    public func search(_ query: String, limit: Int = 60) -> [Emoji] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var scored: [(Emoji, Int, Int)] = []
        let flag = byRegionCode[q]
        for (i, e) in all.enumerated() {
            var score = 0
            if e.value == flag?.value { score = 110 } // "us", "gb": the flag first
            else if e.name == q { score = 100 }
            else if e.name.hasPrefix(q) { score = 80 }
            else if e.keywords.contains(q) { score = 70 }
            else if e.name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { score = 60 }
            else if e.keywords.contains(where: { $0.hasPrefix(q) }) { score = 40 }
            if score > 0 { scored.append((e, score, i)) }
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }.prefix(limit).map(\.0)
    }
}

/// Recently used emoji and preferred skin tones, stored in the keyboard's own
/// defaults (works without Full Access).
public final class EmojiRecents {
    static let recentsKey = "emoji.recents.v1"
    static let tonesKey = "emoji.tones.v1"
    public static let capacity = 32
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var recents: [String] { defaults.stringArray(forKey: Self.recentsKey) ?? [] }

    public func record(_ emoji: String) {
        var r = recents
        r.removeAll { $0 == emoji }
        r.insert(emoji, at: 0)
        defaults.set(Array(r.prefix(Self.capacity)), forKey: Self.recentsKey)
    }

    public func tone(for base: String) -> SkinTone {
        let map = defaults.dictionary(forKey: Self.tonesKey) as? [String: Int] ?? [:]
        return SkinTone(rawValue: map[base] ?? 0) ?? .none
    }

    public func setTone(_ tone: SkinTone, for base: String) {
        var map = defaults.dictionary(forKey: Self.tonesKey) as? [String: Int] ?? [:]
        map[base] = tone.rawValue
        defaults.set(map, forKey: Self.tonesKey)
    }

    public func clear() {
        defaults.removeObject(forKey: Self.recentsKey)
    }
}
