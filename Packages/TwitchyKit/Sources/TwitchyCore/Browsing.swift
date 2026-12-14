import Foundation

/// M6 browsing models. Pure value types persisted in PersonalData;
/// filtering/sorting over Helix models lives in TwitchyAPI.

public enum StreamSort: String, Codable, Sendable, CaseIterable {
    case viewers, startedNewest, startedOldest, name
    public var label: String {
        switch self {
        case .viewers: "Most viewers"
        case .startedNewest: "Recently started"
        case .startedOldest: "Longest live"
        case .name: "Channel name"
        }
    }
}

public enum ChannelSort: String, Codable, Sendable, CaseIterable {
    case liveFirst, name, recentlyFollowed, longestFollowed
    public var label: String {
        switch self {
        case .liveFirst: "Live first"
        case .name: "Name"
        case .recentlyFollowed: "Recently followed"
        case .longestFollowed: "Longest followed"
        }
    }
}

public enum CategorySort: String, Codable, Sendable, CaseIterable {
    case popular, name
    public var label: String { self == .popular ? "Most popular" : "Name" }
}

/// A named, reusable stream-list filter preset (M6 saved filters).
public struct SavedStreamFilter: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    /// ISO language code ("en", "de", …); nil = any language.
    public var language: String?
    /// Tags a stream must all carry (case-insensitive).
    public var tags: [String]
    public var minimumViewers: Int
    public var sort: StreamSort
    public init(id: UUID = UUID(), name: String, language: String? = nil,
                tags: [String] = [], minimumViewers: Int = 0,
                sort: StreamSort = .viewers) {
        self.id = id; self.name = name; self.language = language
        self.tags = tags; self.minimumViewers = max(0, minimumViewers)
        self.sort = sort
    }
    // Tolerant decode so future/older presets never break the file.
    enum CodingKeys: String, CodingKey { case id, name, language, tags, minimumViewers, sort }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Filter"
        language = try c.decodeIfPresent(String.self, forKey: .language)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        minimumViewers = max(0, try c.decodeIfPresent(Int.self, forKey: .minimumViewers) ?? 0)
        sort = try c.decodeIfPresent(StreamSort.self, forKey: .sort) ?? .viewers
    }
}

/// Locally followed game/category. Helix has no followed-games
/// endpoint, so this never syncs to Twitch (documented in UI).
public struct FollowedGame: Codable, Sendable, Identifiable, Equatable {
    public var id: String { gameID }
    public var gameID: String
    public var name: String
    public var boxArtURL: String
    public init(gameID: String, name: String, boxArtURL: String) {
        self.gameID = gameID; self.name = name; self.boxArtURL = boxArtURL
    }
}

/// Common Twitch stream language codes for the filter picker.
public enum StreamLanguages {
    public static let common: [(code: String, name: String)] = [
        ("en", "English"), ("de", "German"), ("es", "Spanish"),
        ("fr", "French"), ("pt", "Portuguese"), ("ru", "Russian"),
        ("ja", "Japanese"), ("ko", "Korean"), ("zh", "Chinese"),
        ("it", "Italian"), ("nl", "Dutch"), ("pl", "Polish"),
        ("tr", "Turkish"), ("ar", "Arabic"), ("sv", "Swedish"),
        ("da", "Danish"), ("no", "Norwegian"), ("fi", "Finnish"),
        ("cs", "Czech"), ("hu", "Hungarian"), ("uk", "Ukrainian"),
        ("th", "Thai"), ("vi", "Vietnamese"), ("id", "Indonesian"),
        ("hi", "Hindi"), ("asl", "American Sign Language"),
    ]
    public static func name(for code: String) -> String {
        common.first { $0.code == code }?.name
            ?? Locale.current.localizedString(forLanguageCode: code)
            ?? code.uppercased()
    }
}

/// Pure recent-search list operations (M6), testable without the store.
public enum RecentSearches {
    public static func adding(_ text: String, to list: [String],
                              enabled: Bool, limit: Int = 20) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard enabled, !trimmed.isEmpty else { return list }
        var result = list.filter { $0 != trimmed }
        result.insert(trimmed, at: 0)
        return Array(result.prefix(max(0, limit)))
    }
    public static func removing(_ text: String, from list: [String]) -> [String] {
        list.filter { $0 != text }
    }
}

/// Pure pin/hide ordering for the followed list (M6): pinned first
/// (in pin order), hidden removed, remainder keeps input order.
public enum ChannelOrganisation {
    public static func organise<T>(_ items: [T], login: (T) -> String,
                                   pinned: [String], hidden: [String]) -> [T] {
        let hiddenSet = Set(hidden.map { $0.lowercased() })
        let visible = items.filter { !hiddenSet.contains(login($0).lowercased()) }
        let pinRank = Dictionary(pinned.enumerated().map { ($0.element.lowercased(), $0.offset) },
                                 uniquingKeysWith: { first, _ in first })
        return visible.enumerated().sorted { a, b in
            let ra = pinRank[login(a.element).lowercased()]
            let rb = pinRank[login(b.element).lowercased()]
            switch (ra, rb) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map(\.element)
    }
    public static func toggling(_ login: String, in list: [String]) -> [String] {
        let key = login.lowercased()
        return list.contains(key) ? list.filter { $0 != key } : list + [key]
    }
}
