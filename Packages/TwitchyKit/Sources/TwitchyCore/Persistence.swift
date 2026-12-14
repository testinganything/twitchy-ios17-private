import CryptoKit
import Foundation
import Observation
import Security

public protocol SecretStore: Sendable {
    func read(_ key: String) throws -> Data?
    func write(_ data: Data, key: String) throws
    func delete(_ key: String) throws
}
public struct KeychainStore: SecretStore {
    private let service: String
    public init(service: String) { self.service = service }
    private func query(_ key: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key] }
    public func read(_ key: String) throws -> Data? {
        var q = query(key); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?; let status = SecItemCopyMatching(q as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw ClientError.message("Keychain access failed (\(status)).") }
        return value as? Data
    }
    public func write(_ data: Data, key: String) throws {
        let q = query(key)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = q; item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw ClientError.message("Could not save credentials in Keychain.") }
        } else if status != errSecSuccess { throw ClientError.message("Could not update credentials in Keychain.") }
    }
    public func delete(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ClientError.message("Could not remove Keychain credentials.") }
    }
}
public struct WatchEntry: Codable, Identifiable, Sendable, Equatable {
    public var id: String { "\(login.lowercased())|\(contentType ?? "live")|\(contentID ?? "")" }
    public var login: String
    public var title: String
    public var watchedAt: Date
    public var contentType: String?
    public var contentID: String?
    public var position: Double
    public init(login: String, title: String, position: Double = 0, contentType: String? = nil, contentID: String? = nil) { self.login = login; self.title = title; self.position = position; self.contentType = contentType; self.contentID = contentID; watchedAt = .now }
}
public struct Preferences: Codable, Sendable, Equatable {
    public var darkTheme = true
    public var showChat = true
    public var chatFontSize = 15.0
    public var timestamps = false
    /// "short" or "withSeconds" (ChatTimestampFormat raw values).
    public var chatTimestampFormat = "short"
    public var emotes = true
    public var autoscroll = true
    /// Highlight messages mentioning the signed-in login.
    public var chatMentionHighlight = true
    /// Local chat filters; empty = no filtering (previous behaviour).
    public var chatKeywordFilters: [String] = []
    public var chatIgnoredUsers: [String] = []
    /// Third-party emote provider toggles (M3). All default on, matching
    /// M1 behaviour for preferences saved before these keys existed.
    public var sevenTVEmotes = true
    public var betterTTVEmotes = true
    public var frankerFaceZEmotes = true
    /// Chat emote/badge render sizes in points (M3 size preferences).
    public var chatEmoteSize = 24.0
    public var chatBadgeSize = 17.0
    /// Recently used emote names, most recent first (autocomplete/picker).
    public var recentEmotes: [String] = []
    /// Animate animated emotes; off (or Reduce Motion) shows first frame.
    public var animatedEmotes = true
    public var reduceMotion = false
    public var preferredQuality = "auto"
    public var autoplay = false
    public var pictureInPicture = true
    public var retryPlayback = true
    /// M4 player controls. Speed snaps to PlaybackSpeed.options on use.
    public var playbackSpeed = 1.0
    public var playerVolume = 1.0
    /// Keep audio playing in background (audio background mode is in
    /// Info.plist; device behaviour unverified). Default on: the old
    /// pause-after-1.5s behaviour was a PiP-transition workaround.
    public var backgroundAudio = true
    /// Show chat overlaid on fullscreen video instead of below it.
    public var chatOverlay = false
    /// Fill (crop) video instead of fit.
    public var videoFill = false
    /// PlayerButtonID raw values the user hid from player controls.
    public var hiddenPlayerButtons: [String] = []
    /// M5 download queue: max simultaneous transfers (clamped 1...5).
    public var maxConcurrentDownloads = 2
    /// M5 download storage cap in GB; 0 = unlimited.
    public var downloadStorageLimitGB = 0.0
    /// M5: only start transfers on unmetered connections
    /// (URLSession allowsCellularAccess = false).
    public var downloadsWiFiOnly = false
    /// M6 browsing: persisted stream filter + sorts. Empty language = any.
    public var streamLanguage = ""
    public var streamTags: [String] = []
    public var streamMinimumViewers = 0
    public var streamSort = StreamSort.viewers.rawValue
    public var channelSort = ChannelSort.liveFirst.rawValue
    public var categorySort = CategorySort.popular.rawValue
    /// M6: record recent searches (opt-out) and best-effort local
    /// live notifications via background refresh (default off).
    public var recentSearchesEnabled = true
    public var liveNotifications = false
    /// M7 appearance/layout. Raw values of the SettingsSupport enums;
    /// unknown values fall back to defaults at decode. `appearanceMode`
    /// supersedes `darkTheme` (kept in sync for older builds/sync).
    public var appearanceMode = AppearanceMode.dark.rawValue
    public var accentChoice = AccentChoice.purple.rawValue
    public var listDensity = ListDensity.regular.rawValue
    public var thumbnailSize = ThumbnailSize.medium.rawValue
    public var chatPosition = ChatPosition.below.rawValue
    /// Seconds before player controls auto-hide; 0 = never.
    public var controlsAutoHideSeconds = 4.0
    /// HomeSection raw values in display order; empty = default order.
    public var homeSectionsOrder: [String] = []
    public var hiddenHomeSections: [String] = []
    public init() {}

    // Tolerant decode: preferences saved by older builds (missing newer
    // keys) load with defaults instead of failing the whole file.
    enum CodingKeys: String, CodingKey {
        case darkTheme, showChat, chatFontSize, timestamps, chatTimestampFormat
        case emotes, autoscroll, chatMentionHighlight, chatKeywordFilters
        case chatIgnoredUsers, sevenTVEmotes, betterTTVEmotes, frankerFaceZEmotes
        case chatEmoteSize, chatBadgeSize, recentEmotes, animatedEmotes
        case reduceMotion, preferredQuality, autoplay
        case pictureInPicture, retryPlayback, playbackSpeed, playerVolume
        case backgroundAudio, chatOverlay, videoFill, hiddenPlayerButtons
        case maxConcurrentDownloads, downloadStorageLimitGB, downloadsWiFiOnly
        case streamLanguage, streamTags, streamMinimumViewers, streamSort
        case channelSort, categorySort, recentSearchesEnabled, liveNotifications
        case appearanceMode, accentChoice, listDensity, thumbnailSize
        case chatPosition, controlsAutoHideSeconds, homeSectionsOrder, hiddenHomeSections
    }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Preferences()
        darkTheme = try container.decodeIfPresent(Bool.self, forKey: .darkTheme) ?? defaults.darkTheme
        showChat = try container.decodeIfPresent(Bool.self, forKey: .showChat) ?? defaults.showChat
        chatFontSize = try container.decodeIfPresent(Double.self, forKey: .chatFontSize) ?? defaults.chatFontSize
        timestamps = try container.decodeIfPresent(Bool.self, forKey: .timestamps) ?? defaults.timestamps
        chatTimestampFormat = try container.decodeIfPresent(String.self, forKey: .chatTimestampFormat) ?? defaults.chatTimestampFormat
        emotes = try container.decodeIfPresent(Bool.self, forKey: .emotes) ?? defaults.emotes
        autoscroll = try container.decodeIfPresent(Bool.self, forKey: .autoscroll) ?? defaults.autoscroll
        chatMentionHighlight = try container.decodeIfPresent(Bool.self, forKey: .chatMentionHighlight) ?? defaults.chatMentionHighlight
        chatKeywordFilters = try container.decodeIfPresent([String].self, forKey: .chatKeywordFilters) ?? defaults.chatKeywordFilters
        chatIgnoredUsers = try container.decodeIfPresent([String].self, forKey: .chatIgnoredUsers) ?? defaults.chatIgnoredUsers
        sevenTVEmotes = try container.decodeIfPresent(Bool.self, forKey: .sevenTVEmotes) ?? defaults.sevenTVEmotes
        betterTTVEmotes = try container.decodeIfPresent(Bool.self, forKey: .betterTTVEmotes) ?? defaults.betterTTVEmotes
        frankerFaceZEmotes = try container.decodeIfPresent(Bool.self, forKey: .frankerFaceZEmotes) ?? defaults.frankerFaceZEmotes
        chatEmoteSize = min(48, max(14, try container.decodeIfPresent(Double.self, forKey: .chatEmoteSize) ?? defaults.chatEmoteSize))
        chatBadgeSize = min(32, max(10, try container.decodeIfPresent(Double.self, forKey: .chatBadgeSize) ?? defaults.chatBadgeSize))
        recentEmotes = try container.decodeIfPresent([String].self, forKey: .recentEmotes) ?? defaults.recentEmotes
        animatedEmotes = try container.decodeIfPresent(Bool.self, forKey: .animatedEmotes) ?? defaults.animatedEmotes
        reduceMotion = try container.decodeIfPresent(Bool.self, forKey: .reduceMotion) ?? defaults.reduceMotion
        preferredQuality = try container.decodeIfPresent(String.self, forKey: .preferredQuality) ?? defaults.preferredQuality
        autoplay = try container.decodeIfPresent(Bool.self, forKey: .autoplay) ?? defaults.autoplay
        pictureInPicture = try container.decodeIfPresent(Bool.self, forKey: .pictureInPicture) ?? defaults.pictureInPicture
        retryPlayback = try container.decodeIfPresent(Bool.self, forKey: .retryPlayback) ?? defaults.retryPlayback
        playbackSpeed = min(2, max(0.5, try container.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? defaults.playbackSpeed))
        playerVolume = min(1, max(0, try container.decodeIfPresent(Double.self, forKey: .playerVolume) ?? defaults.playerVolume))
        backgroundAudio = try container.decodeIfPresent(Bool.self, forKey: .backgroundAudio) ?? defaults.backgroundAudio
        chatOverlay = try container.decodeIfPresent(Bool.self, forKey: .chatOverlay) ?? defaults.chatOverlay
        videoFill = try container.decodeIfPresent(Bool.self, forKey: .videoFill) ?? defaults.videoFill
        hiddenPlayerButtons = try container.decodeIfPresent([String].self, forKey: .hiddenPlayerButtons) ?? defaults.hiddenPlayerButtons
        maxConcurrentDownloads = min(5, max(1, try container.decodeIfPresent(Int.self, forKey: .maxConcurrentDownloads) ?? defaults.maxConcurrentDownloads))
        downloadStorageLimitGB = max(0, try container.decodeIfPresent(Double.self, forKey: .downloadStorageLimitGB) ?? defaults.downloadStorageLimitGB)
        downloadsWiFiOnly = try container.decodeIfPresent(Bool.self, forKey: .downloadsWiFiOnly) ?? defaults.downloadsWiFiOnly
        streamLanguage = try container.decodeIfPresent(String.self, forKey: .streamLanguage) ?? defaults.streamLanguage
        streamTags = try container.decodeIfPresent([String].self, forKey: .streamTags) ?? defaults.streamTags
        streamMinimumViewers = max(0, try container.decodeIfPresent(Int.self, forKey: .streamMinimumViewers) ?? defaults.streamMinimumViewers)
        streamSort = try container.decodeIfPresent(String.self, forKey: .streamSort) ?? defaults.streamSort
        channelSort = try container.decodeIfPresent(String.self, forKey: .channelSort) ?? defaults.channelSort
        categorySort = try container.decodeIfPresent(String.self, forKey: .categorySort) ?? defaults.categorySort
        recentSearchesEnabled = try container.decodeIfPresent(Bool.self, forKey: .recentSearchesEnabled) ?? defaults.recentSearchesEnabled
        liveNotifications = try container.decodeIfPresent(Bool.self, forKey: .liveNotifications) ?? defaults.liveNotifications
        // M7 migration: pre-M7 files have darkTheme but no appearanceMode.
        if let raw = try container.decodeIfPresent(String.self, forKey: .appearanceMode),
           AppearanceMode(rawValue: raw) != nil {
            appearanceMode = raw
        } else {
            appearanceMode = AppearanceMode.migrated(darkTheme: darkTheme).rawValue
        }
        accentChoice = Self.valid(try container.decodeIfPresent(String.self, forKey: .accentChoice),
                                  AccentChoice.self, defaults.accentChoice)
        listDensity = Self.valid(try container.decodeIfPresent(String.self, forKey: .listDensity),
                                 ListDensity.self, defaults.listDensity)
        thumbnailSize = Self.valid(try container.decodeIfPresent(String.self, forKey: .thumbnailSize),
                                   ThumbnailSize.self, defaults.thumbnailSize)
        chatPosition = Self.valid(try container.decodeIfPresent(String.self, forKey: .chatPosition),
                                  ChatPosition.self, defaults.chatPosition)
        controlsAutoHideSeconds = min(30, max(0, try container.decodeIfPresent(Double.self, forKey: .controlsAutoHideSeconds) ?? defaults.controlsAutoHideSeconds))
        homeSectionsOrder = try container.decodeIfPresent([String].self, forKey: .homeSectionsOrder) ?? defaults.homeSectionsOrder
        hiddenHomeSections = try container.decodeIfPresent([String].self, forKey: .hiddenHomeSections) ?? defaults.hiddenHomeSections
    }
    private static func valid<T: RawRepresentable>(_ raw: String?, _ type: T.Type, _ fallback: String) -> String where T.RawValue == String {
        guard let raw, T(rawValue: raw) != nil else { return fallback }
        return raw
    }
    // Typed M7 accessors (raw storage stays tolerant).
    public var appearance: AppearanceMode { AppearanceMode(rawValue: appearanceMode) ?? .dark }
    public var accent: AccentChoice { AccentChoice(rawValue: accentChoice) ?? .purple }
    public var density: ListDensity { ListDensity(rawValue: listDensity) ?? .regular }
    public var thumbnails: ThumbnailSize { ThumbnailSize(rawValue: thumbnailSize) ?? .medium }
    public var chatLayout: ChatPosition { ChatPosition(rawValue: chatPosition) ?? .below }
}
public struct WatchSession: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var login: String
    public var seconds: Double
    public var startedAt: Date
    public var watchedAt: Date
    public init(id: UUID = UUID(), login: String, seconds: Double = 0, startedAt: Date = .now, watchedAt: Date = .now) {
        self.id = id; self.login = login.lowercased(); self.seconds = seconds; self.startedAt = startedAt; self.watchedAt = watchedAt
    }
}
public struct ChannelInterest: Sendable {
    public var login: String
    public var seconds: Double
    public var visits: Int
    public var score: Double { seconds / 60 + Double(visits) * 5 }
}
public struct OAuthAppSettings: Codable, Sendable, Equatable {
    public var clientID: String
    public var deviceClientID: String
    public var redirect: String

    public var deviceClientIDWasEntered: Bool?

    public static func usableClientID(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isFormerBundledClientID(_ id: String) -> Bool {
        // Compare the old default without distributing it as a registration.
        let fingerprint = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return fingerprint == "c91d1a40881602312efaf382da291b35993eccecdfa8e6d9c22a83f41844a12b"
    }

    public var usingOwnRegistration: Self? {
        let browser = Self.usableClientID(clientID), device = Self.usableClientID(deviceClientID)
        let ownBrowser = Self.isFormerBundledClientID(browser) ? "" : browser
        let ownDevice = deviceClientIDWasEntered != true && Self.isFormerBundledClientID(device) ? "" : device
        guard !ownBrowser.isEmpty || !ownDevice.isEmpty else { return nil }
        return Self(clientID: ownBrowser, deviceClientID: ownDevice, redirect: redirect, deviceClientIDWasEntered: deviceClientIDWasEntered)
    }

    public init(clientID: String, deviceClientID: String, redirect: String, deviceClientIDWasEntered: Bool? = nil) {
        self.clientID = clientID
        self.deviceClientID = deviceClientID
        self.redirect = redirect
        self.deviceClientIDWasEntered = deviceClientIDWasEntered
    }
}
public struct PersonalData: Codable, Sendable {
    public var favorites: [String] = []
    /// M5 timestamped bookmarks; optional so older files decode.
    public var bookmarks: [ContentBookmark]? = nil
    /// M6 local organisation; optional so older files decode.
    public var followedGames: [FollowedGame]? = nil
    public var savedFilters: [SavedStreamFilter]? = nil
    public var pinnedChannels: [String]? = nil
    public var hiddenChannels: [String]? = nil
    public var history: [WatchEntry] = []
    public var recentSearches: [String] = []
    public var watchSessions: [WatchSession]? = nil
    public var historyClearedAt: Date? = nil
    public var oauthSettings: OAuthAppSettings? = nil
    public var proxyConfiguration: StreamingProxyConfiguration? = nil
    public var preferences = Preferences()
    public var onboardingComplete = false
    public var modifiedAt = Date()
    public init() {}
}
@MainActor @Observable public final class PersonalStore {
    public var data: PersonalData { didSet { save(); if !applyingRemote { onChange?(oldValue, data) } } }
    @ObservationIgnored public var onChange: ((PersonalData, PersonalData) -> Void)?
    @ObservationIgnored private var applyingRemote = false
    public private(set) var error: String?
    private let url: URL
    public init(url: URL = PersonalStore.defaultURL) {
        self.url = url
        data = PersonalData()
        do {
            if FileManager.default.fileExists(atPath: url.path) { data = try JSONDecoder().decode(PersonalData.self, from: Data(contentsOf: url)) }
        } catch { self.error = "Saved preferences could not be read. The existing file has been preserved." }
    }
    public static var defaultURL: URL { TwitchyStoragePaths.directory.appendingPathComponent("personal.json") }
    private func save() {
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(data).write(to: url, options: .atomic); error = nil }
        catch { self.error = "Your preferences could not be saved. \(error.localizedDescription)" }
    }
    public func favorite(_ login: String) { if data.favorites.contains(login) { data.favorites.removeAll { $0 == login } } else { data.favorites.append(login) }; data.modifiedAt = .now }
    public func addBookmark(_ bookmark: ContentBookmark) {
        data.bookmarks = BookmarkList.adding(bookmark, to: data.bookmarks ?? [])
        data.modifiedAt = .now
    }
    public func removeBookmark(id: UUID) {
        data.bookmarks = BookmarkList.removing(id: id, from: data.bookmarks ?? [])
        data.modifiedAt = .now
    }
    public func watched(_ entry: WatchEntry) { data.history.removeAll { $0.id == entry.id }; data.history.insert(entry, at: 0); data.history = Array(data.history.prefix(100)); data.modifiedAt = .now }
    public func applySynced(_ update: (inout PersonalData) throws -> Void) rethrows {
        applyingRemote = true; defer { applyingRemote = false }; try update(&data)
    }
    public func recordViewing(_ session: WatchSession) {
        guard session.seconds.isFinite, session.seconds > 0 else { return }
        var sessions = data.watchSessions ?? []
        sessions.removeAll { $0.id == session.id }; sessions.append(session)
        data.watchSessions = sessions.sorted { $0.watchedAt > $1.watchedAt }.prefix(2000).map { $0 }
    }
    public var interests: [ChannelInterest] {
        let groups = Dictionary(grouping: (data.watchSessions ?? []).filter { $0.seconds >= 5 }, by: \.login)
        return groups.map { login, sessions in
            ChannelInterest(login: login, seconds: sessions.reduce(0) { $0 + $1.seconds }, visits: sessions.count)
        }.sorted { $0.score == $1.score ? $0.login < $1.login : $0.score > $1.score }
    }
    public func clearHistory() { data.history = []; data.watchSessions = []; data.historyClearedAt = .now }
    public func searched(_ text: String) {
        data.recentSearches = RecentSearches.adding(text, to: data.recentSearches,
                                                    enabled: data.preferences.recentSearchesEnabled)
    }
    public func removeRecentSearch(_ text: String) {
        data.recentSearches = RecentSearches.removing(text, from: data.recentSearches); data.modifiedAt = .now
    }
    public func clearRecentSearches() { data.recentSearches = []; data.modifiedAt = .now }
    public func toggleFollowedGame(_ game: FollowedGame) {
        var games = data.followedGames ?? []
        if games.contains(where: { $0.gameID == game.gameID }) { games.removeAll { $0.gameID == game.gameID } }
        else { games.append(game) }
        data.followedGames = games; data.modifiedAt = .now
    }
    public func isFollowingGame(_ gameID: String) -> Bool {
        (data.followedGames ?? []).contains { $0.gameID == gameID }
    }
    public func saveFilter(_ filter: SavedStreamFilter) {
        var filters = data.savedFilters ?? []
        if let index = filters.firstIndex(where: { $0.id == filter.id }) { filters[index] = filter }
        else { filters.append(filter) }
        data.savedFilters = filters; data.modifiedAt = .now
    }
    public func deleteFilter(id: UUID) {
        data.savedFilters = (data.savedFilters ?? []).filter { $0.id != id }; data.modifiedAt = .now
    }
    public func togglePinned(_ login: String) {
        data.pinnedChannels = ChannelOrganisation.toggling(login, in: data.pinnedChannels ?? [])
        data.modifiedAt = .now
    }
    public func toggleHidden(_ login: String) {
        data.hiddenChannels = ChannelOrganisation.toggling(login, in: data.hiddenChannels ?? [])
        data.modifiedAt = .now
    }
}

/// tvOS permits writable files in Caches. CloudKit restores evicted data; credentials stay in Keychain.
public enum TwitchyStoragePaths {
    public static var directory: URL {
        #if os(tvOS)
        URL.cachesDirectory.appendingPathComponent("Twitchy", isDirectory: true)
        #else
        URL.applicationSupportDirectory.appendingPathComponent("Twitchy", isDirectory: true)
        #endif
    }
}
