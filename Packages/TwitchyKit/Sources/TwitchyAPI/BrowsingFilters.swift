import Foundation
import TwitchyCore

/// M6 pure stream filtering/sorting over Helix models. Client-side
/// only: Helix streams accepts language/game filters server-side for
/// some endpoints, but followed streams does not, so one consistent
/// client-side pass is applied to every list.
public enum StreamBrowsing {
    public static func matches(_ stream: TwitchStream, language: String?,
                               tags: [String], minimumViewers: Int) -> Bool {
        if let language, !language.isEmpty,
           (stream.language ?? "").lowercased() != language.lowercased() { return false }
        if stream.viewerCount < minimumViewers { return false }
        if !tags.isEmpty {
            let present = Set((stream.tags ?? []).map { $0.lowercased() })
            for tag in tags where !present.contains(tag.lowercased()) { return false }
        }
        return true
    }

    public static func filter(_ streams: [TwitchStream], language: String?,
                              tags: [String], minimumViewers: Int) -> [TwitchStream] {
        streams.filter { matches($0, language: language, tags: tags, minimumViewers: minimumViewers) }
    }

    public static func filter(_ streams: [TwitchStream], using preset: SavedStreamFilter) -> [TwitchStream] {
        sort(filter(streams, language: preset.language, tags: preset.tags,
                    minimumViewers: preset.minimumViewers), by: preset.sort)
    }

    public static func sort(_ streams: [TwitchStream], by sort: StreamSort) -> [TwitchStream] {
        streams.sorted { a, b in
            switch sort {
            case .viewers:
                if a.viewerCount != b.viewerCount { return a.viewerCount > b.viewerCount }
            case .startedNewest:
                if a.startedAt != b.startedAt { return (a.startedAt ?? "") > (b.startedAt ?? "") }
            case .startedOldest:
                if a.startedAt != b.startedAt { return (a.startedAt ?? "9999") < (b.startedAt ?? "9999") }
            case .name:
                break
            }
            let byName = a.userName.localizedCaseInsensitiveCompare(b.userName)
            return byName == .orderedSame ? a.id < b.id : byName == .orderedAscending
        }
    }

    /// Distinct tags present in a list, most frequent first.
    public static func availableTags(in streams: [TwitchStream]) -> [String] {
        var counts: [String: Int] = [:]
        var display: [String: String] = [:]
        for stream in streams {
            for tag in stream.tags ?? [] {
                let key = tag.lowercased()
                counts[key, default: 0] += 1
                if display[key] == nil { display[key] = tag }
            }
        }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .compactMap { display[$0.key] }
    }

    public static func sortChannels(_ channels: [FollowedChannel],
                                    liveIDs: Set<String>, by sort: ChannelSort) -> [FollowedChannel] {
        channels.sorted { a, b in
            switch sort {
            case .liveFirst:
                let la = liveIDs.contains(a.id), lb = liveIDs.contains(b.id)
                if la != lb { return la }
            case .recentlyFollowed:
                if a.followedAt != b.followedAt { return a.followedAt > b.followedAt }
            case .longestFollowed:
                if a.followedAt != b.followedAt { return a.followedAt < b.followedAt }
            case .name:
                break
            }
            let byName = a.broadcasterName.localizedCaseInsensitiveCompare(b.broadcasterName)
            return byName == .orderedSame ? a.id < b.id : byName == .orderedAscending
        }
    }

    public static func sortCategories(_ categories: [TwitchCategory],
                                      by sort: CategorySort) -> [TwitchCategory] {
        // Helix games/top order is popularity; preserve it for .popular.
        switch sort {
        case .popular: return categories
        case .name:
            return categories.sorted {
                let order = $0.name.localizedCaseInsensitiveCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
        }
    }
}
