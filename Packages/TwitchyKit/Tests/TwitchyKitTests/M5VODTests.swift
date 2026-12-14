import Testing
import Foundation
@testable import TwitchyCore
@testable import TwitchyAPI
@testable import TwitchyPlayback

struct M5VODTests {
    private func bookmark(position: Double, id: String = "v1") -> ContentBookmark {
        ContentBookmark(contentType: "vod", contentID: id, login: "Alice",
                        channelName: "Alice", title: "Stream", position: position)
    }

    @Test func bookmarkLabelAndClamp() {
        #expect(ContentBookmark.timestampLabel(65) == "1:05")
        #expect(ContentBookmark.timestampLabel(3661) == "1:01:01")
        #expect(bookmark(position: -5).position == 0)
        #expect(bookmark(position: .nan).position == 0)
        #expect(bookmark(position: 10).login == "alice")
    }

    @Test func bookmarkListDedupesNearAndSortsForContent() {
        var list = BookmarkList.adding(bookmark(position: 100), to: [])
        list = BookmarkList.adding(bookmark(position: 101), to: list) // replaces
        #expect(list.count == 1)
        list = BookmarkList.adding(bookmark(position: 50), to: list)
        list = BookmarkList.adding(bookmark(position: 10, id: "other"), to: list)
        let mine = BookmarkList.forContent(type: "vod", id: "v1", in: list)
        #expect(mine.map(\.position) == [50, 101])
        #expect(BookmarkList.removing(id: mine[0].id, from: list).count == 2)
    }

    @Test func bookmarkTolerantDecode() throws {
        let json = Data(#"{"contentID":"v9","position":42}"#.utf8)
        let decoded = try JSONDecoder().decode(ContentBookmark.self, from: json)
        #expect(decoded.contentID == "v9")
        #expect(decoded.contentType == "vod")
        #expect(decoded.label == "0:42")
    }

    @Test func personalDataOldJSONDecodesWithoutBookmarks() throws {
        // Minimal legacy shape: synthesized decode needs the non-optional
        // keys; bookmarks must not be one of them.
        var data = PersonalData()
        data.bookmarks = [bookmark(position: 5)]
        let encoded = try JSONEncoder().encode(data)
        let restored = try JSONDecoder().decode(PersonalData.self, from: encoded)
        #expect(restored.bookmarks?.count == 1)
    }

    @Test func downloadQueueSlotsAndBackoff() {
        let a = UUID(), b = UUID(), c = UUID()
        #expect(DownloadQueuePolicy.startable(queued: [a, b, c], runningCount: 1, maxConcurrent: 2) == [a])
        #expect(DownloadQueuePolicy.startable(queued: [a], runningCount: 2, maxConcurrent: 2).isEmpty)
        #expect(DownloadQueuePolicy.clampedConcurrency(99) == 5)
        #expect(DownloadQueuePolicy.retryDelay(attempt: 1) == 5)
        #expect(DownloadQueuePolicy.retryDelay(attempt: 3) == 45)
        #expect(DownloadQueuePolicy.retryDelay(attempt: 4) == nil)
        #expect(DownloadQueuePolicy.isRetryable(URLError(.timedOut)))
        #expect(!DownloadQueuePolicy.isRetryable(URLError(.cancelled)))
        #expect(!DownloadQueuePolicy.isRetryable(CancellationError()))
        #expect(DownloadQueuePolicy.exceedsStorageLimit(currentBytes: 10, limitBytes: 10))
        #expect(!DownloadQueuePolicy.exceedsStorageLimit(currentBytes: 10, limitBytes: 0))
    }

    @Test func followedVODMergeDedupesAndOrdersNewestFirst() {
        func video(_ id: String, _ created: String) -> Video {
            Video(id: id, userId: "u", userLogin: "alice", title: id,
                  thumbnailUrl: "", duration: "1h", url: "", createdAt: created)
        }
        let merged = FollowedVODs.merge([
            [video("1", "2026-12-01T00:00:00Z"), video("2", "2026-12-03T00:00:00Z")],
            [video("2", "2026-12-03T00:00:00Z"), video("3", "2026-12-02T00:00:00Z")],
        ])
        #expect(merged.map(\.id) == ["2", "3", "1"])
        #expect(FollowedVODs.merge([[video("1", "2026-12-01T00:00:00Z")]], limit: 0).isEmpty)
    }

    @Test func searchQueryBuildingHonoursHelixScoping() {
        #expect(HelixSearchQuery.videos(gameID: "g1")["game_id"] == "g1")
        #expect(HelixSearchQuery.clips() == nil) // no global clip search
        #expect(HelixSearchQuery.clips(broadcasterID: "b1")?["broadcaster_id"] == "b1")
        #expect(HelixSearchQuery.clips(gameID: "g1", after: "cur")?["after"] == "cur")
    }

    @Test func downloadPreferencesTolerantDecode() throws {
        let json = Data(#"{"darkTheme":true}"#.utf8)
        let prefs = try JSONDecoder().decode(Preferences.self, from: json)
        #expect(prefs.maxConcurrentDownloads == 2)
        #expect(prefs.downloadStorageLimitGB == 0)
        #expect(!prefs.downloadsWiFiOnly)
    }
}
