import Testing
import Foundation
@testable import TwitchyCore
@testable import TwitchyAPI

struct M6BrowsingTests {
    private func stream(_ id: String, viewers: Int, language: String? = "en",
                        tags: [String]? = nil, started: String? = nil,
                        name: String? = nil) -> TwitchStream {
        TwitchStream(id: id, userId: "u\(id)", userLogin: "user\(id)",
                     userName: name ?? "User\(id)", gameId: "g1", gameName: "Game",
                     title: "Title", viewerCount: viewers, thumbnailUrl: "",
                     language: language, tags: tags, startedAt: started)
    }

    @Test func languageTagAndViewerFilter() {
        let streams = [
            stream("1", viewers: 500, language: "en", tags: ["English", "Speedrun"]),
            stream("2", viewers: 50, language: "de", tags: ["Deutsch"]),
            stream("3", viewers: 5, language: "en", tags: ["Speedrun"]),
            stream("4", viewers: 900, language: nil, tags: nil),
        ]
        #expect(StreamBrowsing.filter(streams, language: "EN", tags: [],
                                      minimumViewers: 0).map(\.id) == ["1", "3"])
        #expect(StreamBrowsing.filter(streams, language: nil, tags: ["speedrun"],
                                      minimumViewers: 100).map(\.id) == ["1"])
        #expect(StreamBrowsing.filter(streams, language: nil, tags: ["English", "Speedrun"],
                                      minimumViewers: 0).map(\.id) == ["1"])
        #expect(StreamBrowsing.filter(streams, language: nil, tags: [],
                                      minimumViewers: 0).count == 4)
    }

    @Test func streamSorting() {
        let streams = [
            stream("1", viewers: 10, started: "2026-12-14T10:00:00Z", name: "bravo"),
            stream("2", viewers: 99, started: "2026-12-14T12:00:00Z", name: "Alpha"),
            stream("3", viewers: 99, started: "2026-12-14T08:00:00Z", name: "charlie"),
        ]
        #expect(StreamBrowsing.sort(streams, by: .viewers).map(\.id) == ["2", "3", "1"])
        #expect(StreamBrowsing.sort(streams, by: .startedNewest).map(\.id) == ["2", "1", "3"])
        #expect(StreamBrowsing.sort(streams, by: .startedOldest).map(\.id) == ["3", "1", "2"])
        #expect(StreamBrowsing.sort(streams, by: .name).map(\.id) == ["2", "1", "3"])
    }

    @Test func availableTagsByFrequency() {
        let streams = [stream("1", viewers: 1, tags: ["A", "b"]),
                       stream("2", viewers: 1, tags: ["a", "C"])]
        #expect(StreamBrowsing.availableTags(in: streams) == ["A", "b", "C"])
    }

    @Test func savedFilterApplyAndTolerantDecode() throws {
        let preset = SavedStreamFilter(name: "EN speedruns", language: "en",
                                       tags: ["Speedrun"], minimumViewers: 100,
                                       sort: .startedNewest)
        let streams = [stream("1", viewers: 500, tags: ["Speedrun"],
                              started: "2026-12-14T09:00:00Z"),
                       stream("2", viewers: 500, tags: ["Speedrun"],
                              started: "2026-12-14T11:00:00Z"),
                       stream("3", viewers: 10, tags: ["Speedrun"])]
        #expect(StreamBrowsing.filter(streams, using: preset).map(\.id) == ["2", "1"])
        let decoded = try JSONDecoder().decode(
            SavedStreamFilter.self, from: Data(#"{"name":"Old"}"#.utf8))
        #expect(decoded.name == "Old" && decoded.tags.isEmpty && decoded.sort == .viewers)
        let roundTrip = try JSONDecoder().decode(
            SavedStreamFilter.self, from: JSONEncoder().encode(preset))
        #expect(roundTrip == preset)
    }

    @Test func channelSortAndOrganisation() {
        func channel(_ id: String, _ name: String, _ followed: String) -> FollowedChannel {
            FollowedChannel(broadcasterId: id, broadcasterLogin: name.lowercased(),
                            broadcasterName: name, followedAt: followed)
        }
        let channels = [channel("1", "bravo", "2025-01-01T00:00:00Z"),
                        channel("2", "Alpha", "2026-01-01T00:00:00Z"),
                        channel("3", "charlie", "2024-01-01T00:00:00Z")]
        #expect(StreamBrowsing.sortChannels(channels, liveIDs: ["3"], by: .liveFirst)
            .map(\.id) == ["3", "2", "1"])
        #expect(StreamBrowsing.sortChannels(channels, liveIDs: [], by: .recentlyFollowed)
            .map(\.id) == ["2", "1", "3"])
        #expect(StreamBrowsing.sortChannels(channels, liveIDs: [], by: .longestFollowed)
            .map(\.id) == ["3", "1", "2"])
        let organised = ChannelOrganisation.organise(
            channels, login: \.broadcasterLogin,
            pinned: ["charlie", "alpha"], hidden: ["bravo"])
        #expect(organised.map(\.id) == ["3", "2"])
        #expect(ChannelOrganisation.toggling("Alpha", in: []) == ["alpha"])
        #expect(ChannelOrganisation.toggling("alpha", in: ["alpha"]).isEmpty)
    }

    @Test func recentSearchOperations() {
        var list = RecentSearches.adding("  zelda ", to: [], enabled: true)
        list = RecentSearches.adding("mario", to: list, enabled: true)
        list = RecentSearches.adding("zelda", to: list, enabled: true)
        #expect(list == ["zelda", "mario"])
        #expect(RecentSearches.adding("secret", to: list, enabled: false) == list)
        #expect(RecentSearches.removing("zelda", from: list) == ["mario"])
    }

    @Test func streamDecodesNewFieldsAndOldPayload() throws {
        let json = #"{"id":"1","user_id":"2","user_login":"a","user_name":"A","game_id":"3","game_name":"G","title":"T","viewer_count":7,"thumbnail_url":"","language":"de","tags":["Deutsch"],"started_at":"2026-12-14T10:00:00Z","is_mature":false}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let decoded = try decoder.decode(TwitchStream.self, from: Data(json.utf8))
        #expect(decoded.language == "de" && decoded.tags == ["Deutsch"])
        let old = #"{"id":"1","user_id":"2","user_login":"a","user_name":"A","game_id":"3","game_name":"G","title":"T","viewer_count":7,"thumbnail_url":""}"#
        let legacy = try decoder.decode(TwitchStream.self, from: Data(old.utf8))
        #expect(legacy.language == nil && legacy.tags == nil)
    }

    @Test func preferencesDecodeOldJSONWithBrowsingDefaults() throws {
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
        #expect(prefs.streamSort == StreamSort.viewers.rawValue)
        #expect(prefs.recentSearchesEnabled && !prefs.liveNotifications)
        #expect(prefs.streamLanguage.isEmpty && prefs.streamTags.isEmpty)
    }
}
