import Foundation

/// Timestamped bookmark into a VOD or clip (M5). Substitutes for VOD
/// chapters: Helix exposes no public game-chapter endpoint, and stream
/// markers need the `user:read:broadcast` scope plus broadcaster-created
/// markers, so neither is a reliable chapter source. Bookmarks are
/// user-created, local, and honest about their origin.
public struct ContentBookmark: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    /// "vod" or "clip" (matches ChannelSelection.contentType values).
    public var contentType: String
    public var contentID: String
    /// Channel login, for reopening playback.
    public var login: String
    public var channelName: String
    /// Content title at bookmark time.
    public var title: String
    /// User-editable label; defaults to the formatted position.
    public var label: String
    /// Seconds from the start of the content.
    public var position: Double
    public var createdAt: Date

    public init(id: UUID = UUID(), contentType: String, contentID: String,
                login: String, channelName: String, title: String,
                label: String? = nil, position: Double, createdAt: Date = .now) {
        self.id = id
        self.contentType = contentType
        self.contentID = contentID
        self.login = login.lowercased()
        self.channelName = channelName
        self.title = title
        self.position = max(0, position.isFinite ? position : 0)
        self.label = label ?? Self.timestampLabel(self.position)
        self.createdAt = createdAt
    }

    public static func timestampLabel(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // Tolerant decode: fields added later default instead of failing.
    enum CodingKeys: String, CodingKey {
        case id, contentType, contentID, login, channelName, title, label, position, createdAt
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        contentType = try c.decodeIfPresent(String.self, forKey: .contentType) ?? "vod"
        contentID = try c.decodeIfPresent(String.self, forKey: .contentID) ?? ""
        login = (try c.decodeIfPresent(String.self, forKey: .login) ?? "").lowercased()
        channelName = try c.decodeIfPresent(String.self, forKey: .channelName) ?? login
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        position = max(0, try c.decodeIfPresent(Double.self, forKey: .position) ?? 0)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? Self.timestampLabel(position)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
    }
}

/// Pure bookmark-list operations (testable without the store).
public enum BookmarkList {
    /// Insert newest first; a bookmark within 2 s of an existing one for
    /// the same content replaces it instead of duplicating.
    public static func adding(_ bookmark: ContentBookmark, to list: [ContentBookmark],
                              cap: Int = 500) -> [ContentBookmark] {
        var result = list.filter {
            !($0.contentType == bookmark.contentType && $0.contentID == bookmark.contentID
              && abs($0.position - bookmark.position) < 2)
        }
        result.insert(bookmark, at: 0)
        return Array(result.prefix(max(1, cap)))
    }
    public static func removing(id: UUID, from list: [ContentBookmark]) -> [ContentBookmark] {
        list.filter { $0.id != id }
    }
    /// Bookmarks for one piece of content, in playback order — this is
    /// the chapter-like navigation list for a VOD.
    public static func forContent(type: String, id: String,
                                  in list: [ContentBookmark]) -> [ContentBookmark] {
        list.filter { $0.contentType == type && $0.contentID == id }
            .sorted { $0.position < $1.position }
    }
}
