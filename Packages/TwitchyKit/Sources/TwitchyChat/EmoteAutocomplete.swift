import Foundation

/// One selectable emote in autocomplete / the picker, unified across
/// Twitch native emotes, third-party providers and cheermote prefixes.
/// `providerLabel` is display text ("Twitch", "7TV", "BTTV", "FFZ",
/// "Cheermote"); `scopeLabel` is "Channel" or "Global".
public struct ChatEmoteOption: Sendable, Equatable, Identifiable {
    public var id: String { "\(providerLabel)|\(scopeLabel)|\(name)" }
    public let name: String
    public let imageURL: URL?
    public let providerLabel: String
    public let scopeLabel: String
    public let animated: Bool
    public init(name: String, imageURL: URL?, providerLabel: String,
                scopeLabel: String, animated: Bool = false) {
        self.name = name; self.imageURL = imageURL
        self.providerLabel = providerLabel; self.scopeLabel = scopeLabel
        self.animated = animated
    }
}

public struct EmoteGroup: Sendable, Equatable, Identifiable {
    public var id: String { "\(providerLabel)|\(scopeLabel)" }
    public let providerLabel: String
    public let scopeLabel: String
    public let options: [ChatEmoteOption]
    public var title: String { "\(providerLabel) · \(scopeLabel)" }
    public init(providerLabel: String, scopeLabel: String, options: [ChatEmoteOption]) {
        self.providerLabel = providerLabel; self.scopeLabel = scopeLabel
        self.options = options
    }
}

/// Pure autocomplete + recents logic (M3), unit-testable without UI.
///
/// Matching is prefix-based on the word currently being typed (the last
/// whitespace-delimited token), case-insensitive for discovery even
/// though emote names themselves are case-sensitive when sent. Recent
/// emotes rank first, then shorter names, then alphabetical. A word
/// that is already a complete emote name still suggests itself only if
/// longer completions exist, to avoid a useless one-item strip.
public enum EmoteAutocomplete {
    /// The partial word at the end of `text`, or nil when the text is
    /// empty, ends with whitespace, or the word is too short (<2) to
    /// suggest from (single letters match half the catalog).
    public static func currentWord(in text: String) -> String? {
        guard let last = text.last, !last.isWhitespace else { return nil }
        let word = text.split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? ""
        guard word.count >= 2 else { return nil }
        return word
    }

    public static func suggestions(for text: String, options: [ChatEmoteOption],
                                   recents: [String], limit: Int = 24) -> [ChatEmoteOption] {
        guard let word = currentWord(in: text) else { return [] }
        let prefix = word.lowercased()
        var seen = Set<String>()
        let matches = options.filter {
            $0.name.lowercased().hasPrefix(prefix) && seen.insert($0.name).inserted
        }
        let recentRank = Dictionary(uniqueKeysWithValues: recents.enumerated().map { ($1, $0) })
        let sorted = matches.sorted { a, b in
            let ra = recentRank[a.name] ?? Int.max, rb = recentRank[b.name] ?? Int.max
            if ra != rb { return ra < rb }
            if a.name.count != b.name.count { return a.name.count < b.name.count }
            return a.name.lowercased() < b.name.lowercased()
        }
        // Only an exact match and nothing longer: nothing to complete.
        if sorted.count == 1, sorted[0].name == word { return [] }
        return Array(sorted.prefix(limit))
    }

    /// Replace the partial last word with `emoteName` plus a trailing
    /// space, preserving everything before it. Appends when there is no
    /// partial word (picker insertion at end of composer).
    public static func inserting(_ emoteName: String, into text: String) -> String {
        if let word = currentWord(in: text), text.hasSuffix(word), emoteName.lowercased().hasPrefix(word.lowercased()) {
            return String(text.dropLast(word.count)) + emoteName + " "
        }
        if text.isEmpty || text.last?.isWhitespace == true { return text + emoteName + " " }
        return text + " " + emoteName + " "
    }

    /// Most-recent-first recents, de-duplicated, capped. Pure so the
    /// persistence layer (Preferences.recentEmotes) stays trivial.
    public static func recordingUse(of name: String, in recents: [String],
                                    cap: Int = 40) -> [String] {
        var updated = recents.filter { $0 != name }
        updated.insert(name, at: 0)
        return Array(updated.prefix(cap))
    }

    /// Picker search: substring match, case-insensitive; empty query
    /// returns the group unchanged.
    public static func filtered(_ options: [ChatEmoteOption], query: String) -> [ChatEmoteOption] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return options }
        return options.filter { $0.name.lowercased().contains(needle) }
    }
}
