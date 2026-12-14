import Foundation
import Observation

/// M7 settings & polish support types. Raw values are persisted in
/// Preferences as strings so unknown future values decode tolerantly
/// (falling back to defaults) instead of failing the whole file.

public enum AppearanceMode: String, CaseIterable, Sendable {
    case system, dark, light
    public var label: String {
        switch self {
        case .system: "System"
        case .dark: "Dark"
        case .light: "Light"
        }
    }
    /// Migration from the pre-M7 `darkTheme` Bool: true forced dark,
    /// false followed the system (preferredColorScheme(nil)).
    public static func migrated(darkTheme: Bool) -> AppearanceMode {
        darkTheme ? .dark : .system
    }
}

public enum AccentChoice: String, CaseIterable, Sendable {
    case purple, blue, teal, green, orange, pink, red
    public var label: String { rawValue.capitalized }
    /// sRGB hex; purple is the existing TwitchyTheme.accent.
    public var hex: UInt32 {
        switch self {
        case .purple: 0x9146FF
        case .blue: 0x2E7CF6
        case .teal: 0x00A8A8
        case .green: 0x00A86B
        case .orange: 0xE8760A
        case .pink: 0xE83E8C
        case .red: 0xD92B2B
        }
    }
}

public enum ListDensity: String, CaseIterable, Sendable {
    case compact, regular, comfortable
    public var label: String { rawValue.capitalized }
    /// Vertical padding for channel/stream list rows.
    public var rowPadding: Double {
        switch self {
        case .compact: 2
        case .regular: 6
        case .comfortable: 12
        }
    }
    /// Grid spacing for stream-card sections.
    public var gridSpacing: Double {
        switch self {
        case .compact: 12
        case .regular: 24
        case .comfortable: 32
        }
    }
    /// Avatar diameter in channel rows.
    public var avatarSize: Double {
        switch self {
        case .compact: 36
        case .regular: 44
        case .comfortable: 56
        }
    }
}

public enum ThumbnailSize: String, CaseIterable, Sendable {
    case small, medium, large
    public var label: String { rawValue.capitalized }
    /// Minimum adaptive-grid column width for stream cards (iOS).
    public var gridMinimumWidth: Double {
        switch self {
        case .small: 120
        case .medium: 155
        case .large: 220
        }
    }
    /// VOD/clip row thumbnail width; height keeps 16:9.
    public var rowThumbnailWidth: Double {
        switch self {
        case .small: 72
        case .medium: 96
        case .large: 128
        }
    }
}

public enum ChatPosition: String, CaseIterable, Sendable {
    case below, right
    public var label: String {
        switch self {
        case .below: "Below video"
        case .right: "Right of video (wide screens)"
        }
    }
}

/// Home sections that can be reordered/hidden (M7). Raw values persist.
public enum HomeSection: String, CaseIterable, Sendable {
    case featured, recommended, following, history, popular, categories
    public var label: String {
        switch self {
        case .featured: "Featured stream"
        case .recommended: "For you · Live now"
        case .following: "Following · Live now"
        case .history: "Recently watched"
        case .popular: "Popular right now"
        case .categories: "Popular categories"
        }
    }
    /// Resolve persisted order + hidden list into the sections to show:
    /// unknown raw values dropped, missing known sections appended in
    /// default order, hidden removed. Never returns duplicates.
    public static func visible(order: [String], hidden: [String]) -> [HomeSection] {
        var seen = Set<HomeSection>()
        var result: [HomeSection] = []
        for raw in order {
            guard let section = HomeSection(rawValue: raw), !seen.contains(section) else { continue }
            seen.insert(section); result.append(section)
        }
        for section in HomeSection.allCases where !seen.contains(section) {
            result.append(section)
        }
        let hiddenSet = Set(hidden.compactMap(HomeSection.init(rawValue:)))
        return result.filter { !hiddenSet.contains($0) }
    }
    /// Full ordered list (including hidden) for the settings editor.
    public static func ordered(order: [String]) -> [HomeSection] {
        visible(order: order, hidden: [])
    }
}

// MARK: - Searchable settings registry

public struct SettingDescriptor: Identifiable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var section: String
    public var keywords: [String]
    public init(id: String, title: String, section: String, keywords: [String] = []) {
        self.id = id; self.title = title; self.section = section; self.keywords = keywords
    }
}

public enum SettingsRegistry {
    /// One descriptor per user-facing setting/section in SettingsView.
    /// `id` doubles as the scroll-anchor id in the settings form.
    public static let all: [SettingDescriptor] = [
        .init(id: "account", title: "Twitch account", section: "Twitch account", keywords: ["sign in", "login", "oauth", "device flow", "client id"]),
        .init(id: "sources", title: "Streaming sources", section: "Sources", keywords: ["proxy", "server", "playback source", "fallback"]),
        .init(id: "icloud", title: "iCloud Sync", section: "iCloud Sync", keywords: ["sync", "cloudkit", "backup"]),
        .init(id: "quality", title: "Preferred quality", section: "Playback", keywords: ["resolution", "720p", "1080p", "bitrate"]),
        .init(id: "autoplay", title: "Autoplay when opening a channel", section: "Playback", keywords: ["auto play", "start"]),
        .init(id: "pip", title: "Picture in Picture", section: "Playback", keywords: ["pip", "floating", "mini player"]),
        .init(id: "retry", title: "Retry playback after an interruption", section: "Playback", keywords: ["reconnect", "recovery", "stall"]),
        .init(id: "speed", title: "Playback speed", section: "Playback", keywords: ["rate", "fast", "slow"]),
        .init(id: "backgroundAudio", title: "Background audio", section: "Playback", keywords: ["background", "lock screen", "audio only"]),
        .init(id: "chatOverlay", title: "Chat overlay in fullscreen", section: "Playback", keywords: ["overlay", "fullscreen chat"]),
        .init(id: "chatPosition", title: "Chat position", section: "Playback", keywords: ["layout", "right", "below", "side"]),
        .init(id: "controlsAutoHide", title: "Hide player controls after", section: "Playback", keywords: ["auto hide", "controls", "timeout"]),
        .init(id: "videoFill", title: "Fill video (crop to screen)", section: "Playback", keywords: ["aspect", "crop", "fit", "zoom"]),
        .init(id: "playerButtons", title: "Player buttons", section: "Playback", keywords: ["customise", "customize", "toolbar", "sleep timer"]),
        .init(id: "downloads", title: "Downloads", section: "Downloads", keywords: ["offline", "storage", "wi-fi", "queue", "concurrent"]),
        .init(id: "chat", title: "Chat", section: "Chat", keywords: ["emotes", "7tv", "bttv", "ffz", "timestamps", "font", "ignored", "filters", "mentions"]),
        .init(id: "appearance", title: "Appearance", section: "Appearance", keywords: ["theme", "dark", "light", "accent", "colour", "color", "density", "thumbnails", "reduce animations", "motion"]),
        .init(id: "homeSections", title: "Home sections", section: "Appearance", keywords: ["home", "layout", "order", "hide sections"]),
        .init(id: "browsing", title: "Browsing", section: "Browsing", keywords: ["language", "sort", "recent searches", "saved filters", "notifications", "live alerts"]),
        .init(id: "backup", title: "Backup & restore", section: "Data", keywords: ["export", "import", "restore", "json", "transfer"]),
        .init(id: "diagnostics", title: "Diagnostics", section: "Data", keywords: ["debug", "metrics", "errors", "report", "version", "storage"]),
        .init(id: "advanced", title: "Advanced", section: "Advanced", keywords: ["legacy", "browser sign-in", "redirect"]),
        .init(id: "about", title: "About", section: "About", keywords: ["version", "privacy", "licence", "license"]),
    ]

    /// Case/diacritic-insensitive token match: every query token must
    /// appear in the title, section, or keywords. Empty query = all.
    public static func search(_ query: String) -> [SettingDescriptor] {
        let tokens = query.lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return all }
        return all.filter { descriptor in
            let haystack = ([descriptor.title, descriptor.section] + descriptor.keywords)
                .joined(separator: " ").lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }
}

// MARK: - Backup / restore

/// Versioned, secret-free export of preferences + personal data.
/// Deliberately excludes: Keychain session tokens, source access
/// tokens, OAuthAppSettings (incl. Client ID — not a secret, but
/// excluded by default so a backup file never carries account
/// configuration), and proxy configuration.
public struct BackupDocument: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public var version: Int
    public var exportedAt: Date
    public var preferences: Preferences
    public var favorites: [String]
    public var bookmarks: [ContentBookmark]
    public var followedGames: [FollowedGame]
    public var savedFilters: [SavedStreamFilter]
    public var pinnedChannels: [String]
    public var hiddenChannels: [String]
    public var recentSearches: [String]
    public var history: [WatchEntry]

    public init(personal: PersonalData, exportedAt: Date = .now) {
        version = Self.currentVersion
        self.exportedAt = exportedAt
        preferences = personal.preferences
        favorites = personal.favorites
        bookmarks = personal.bookmarks ?? []
        followedGames = personal.followedGames ?? []
        savedFilters = personal.savedFilters ?? []
        pinnedChannels = personal.pinnedChannels ?? []
        hiddenChannels = personal.hiddenChannels ?? []
        recentSearches = personal.recentSearches
        history = personal.history
    }

    enum CodingKeys: String, CodingKey {
        case version, exportedAt, preferences, favorites, bookmarks
        case followedGames, savedFilters, pinnedChannels, hiddenChannels
        case recentSearches, history
    }
    /// Tolerant decode: missing collections default to empty so a
    /// hand-trimmed or older backup still imports.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? .distantPast
        preferences = try c.decodeIfPresent(Preferences.self, forKey: .preferences) ?? Preferences()
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? []
        bookmarks = try c.decodeIfPresent([ContentBookmark].self, forKey: .bookmarks) ?? []
        followedGames = try c.decodeIfPresent([FollowedGame].self, forKey: .followedGames) ?? []
        savedFilters = try c.decodeIfPresent([SavedStreamFilter].self, forKey: .savedFilters) ?? []
        pinnedChannels = try c.decodeIfPresent([String].self, forKey: .pinnedChannels) ?? []
        hiddenChannels = try c.decodeIfPresent([String].self, forKey: .hiddenChannels) ?? []
        recentSearches = try c.decodeIfPresent([String].self, forKey: .recentSearches) ?? []
        history = try c.decodeIfPresent([WatchEntry].self, forKey: .history) ?? []
    }

    public func validate() throws {
        guard version >= 1 else {
            throw ClientError.message("This file is not a Twitchy backup (missing version).")
        }
        guard version <= Self.currentVersion else {
            throw ClientError.message("This backup was made by a newer version of Twitchy (version \(version)). Update the app before importing.")
        }
    }

    /// Apply onto existing personal data, preserving everything the
    /// backup intentionally excludes (OAuth settings, proxy config,
    /// watch sessions, onboarding state).
    public func applied(to personal: PersonalData) -> PersonalData {
        var result = personal
        result.preferences = preferences
        result.favorites = favorites
        result.bookmarks = bookmarks
        result.followedGames = followedGames
        result.savedFilters = savedFilters
        result.pinnedChannels = pinnedChannels
        result.hiddenChannels = hiddenChannels
        result.recentSearches = recentSearches
        result.history = history
        result.modifiedAt = .now
        return result
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
    public static func decoded(from data: Data) throws -> BackupDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(BackupDocument.self, from: data)
        try document.validate()
        return document
    }
    /// Human summary for the import confirmation dialog.
    public var summary: String {
        "\(favorites.count) favourites, \(bookmarks.count) bookmarks, "
            + "\(followedGames.count) followed games, \(savedFilters.count) saved filters, "
            + "\(pinnedChannels.count) pinned, \(hiddenChannels.count) hidden, "
            + "\(recentSearches.count) recent searches, \(history.count) history entries. "
            + "Preferences will be replaced. Sign-in, Client ID and sources are not in the backup and stay unchanged."
    }
}

// MARK: - Diagnostics log

/// Small in-memory ring buffer of recent errors/events for the
/// diagnostics screen. Never persisted, never contains credentials:
/// callers pass already user-facing error strings.
@MainActor @Observable public final class DiagnosticsLog {
    public struct Entry: Identifiable, Sendable {
        public var id = UUID()
        public var date: Date
        public var category: String
        public var message: String
    }
    public private(set) var entries: [Entry] = []
    private let capacity: Int
    public init(capacity: Int = 50) { self.capacity = max(1, capacity) }
    public func record(_ category: String, _ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if entries.last?.category == category, entries.last?.message == trimmed { return }
        entries.append(Entry(date: .now, category: category, message: trimmed))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }
    public func clear() { entries = [] }
}
