import Foundation
import Testing
@testable import TwitchyCore

@Suite struct M7SettingsTests {
    private func samplePersonal() -> PersonalData {
        var personal = PersonalData()
        personal.favorites = ["somechannel"]
        personal.bookmarks = [ContentBookmark(contentType: "vod", contentID: "123",
                                              login: "somechannel", channelName: "SomeChannel",
                                              title: "VOD", position: 90)]
        personal.followedGames = [FollowedGame(gameID: "1", name: "Game", boxArtURL: "https://example.com/a.jpg")]
        personal.savedFilters = [SavedStreamFilter(name: "English", language: "en", tags: ["fps"], minimumViewers: 10)]
        personal.pinnedChannels = ["pinned"]
        personal.hiddenChannels = ["hidden"]
        personal.recentSearches = ["query"]
        personal.history = [WatchEntry(login: "somechannel", title: "Title")]
        personal.preferences.appearanceMode = AppearanceMode.light.rawValue
        personal.preferences.accentChoice = AccentChoice.teal.rawValue
        personal.preferences.listDensity = ListDensity.compact.rawValue
        personal.preferences.recentEmotes = ["KEKW"]
        personal.oauthSettings = OAuthAppSettings(clientID: "secret-client-id",
                                                  deviceClientID: "secret-device-id",
                                                  redirect: "https://example.com/callback")
        return personal
    }

    @Test func backupRoundTripPreservesData() throws {
        let personal = samplePersonal()
        let document = BackupDocument(personal: personal)
        let decoded = try BackupDocument.decoded(from: document.encoded())
        #expect(decoded.version == BackupDocument.currentVersion)
        #expect(decoded.favorites == ["somechannel"])
        #expect(decoded.bookmarks.count == 1)
        #expect(decoded.followedGames.first?.name == "Game")
        #expect(decoded.savedFilters.first?.name == "English")
        #expect(decoded.pinnedChannels == ["pinned"])
        #expect(decoded.hiddenChannels == ["hidden"])
        #expect(decoded.recentSearches == ["query"])
        #expect(decoded.history.count == 1)
        #expect(decoded.preferences.appearance == .light)
        #expect(decoded.preferences.accent == .teal)
        #expect(decoded.preferences.density == .compact)
        #expect(decoded.preferences.recentEmotes == ["KEKW"])
    }

    @Test func backupExcludesSecretsAndClientID() throws {
        let data = try BackupDocument(personal: samplePersonal()).encoded()
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("secret-client-id"))
        #expect(!text.contains("secret-device-id"))
        #expect(!text.contains("oauthSettings"))
        #expect(!text.contains("proxyConfiguration"))
        #expect(!text.lowercased().contains("accesstoken"))
        #expect(!text.lowercased().contains("refreshtoken"))
    }

    @Test func backupApplyPreservesExcludedFields() {
        var existing = PersonalData()
        existing.oauthSettings = OAuthAppSettings(clientID: "keep-me", deviceClientID: "", redirect: "")
        existing.onboardingComplete = true
        let restored = BackupDocument(personal: samplePersonal()).applied(to: existing)
        #expect(restored.oauthSettings?.clientID == "keep-me")
        #expect(restored.onboardingComplete)
        #expect(restored.favorites == ["somechannel"])
    }

    @Test func backupRejectsMissingAndFutureVersions() {
        #expect(throws: (any Error).self) {
            try BackupDocument.decoded(from: Data(#"{"preferences":{}}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            try BackupDocument.decoded(from: Data(#"{"version":99}"#.utf8))
        }
    }

    @Test func backupToleratesMissingCollections() throws {
        let decoded = try BackupDocument.decoded(from: Data(#"{"version":1}"#.utf8))
        #expect(decoded.favorites.isEmpty)
        #expect(decoded.bookmarks.isEmpty)
        #expect(decoded.preferences == Preferences())
    }

    @Test func settingsSearchMatchesTitleSectionAndKeywords() {
        #expect(SettingsRegistry.search("").count == SettingsRegistry.all.count)
        #expect(SettingsRegistry.search("dark").contains { $0.id == "appearance" })
        #expect(SettingsRegistry.search("7tv").contains { $0.id == "chat" })
        #expect(SettingsRegistry.search("export backup").contains { $0.id == "backup" })
        #expect(SettingsRegistry.search("playback quality").contains { $0.id == "quality" })
        #expect(SettingsRegistry.search("zzzznope").isEmpty)
        // Every descriptor id is unique (scroll anchors must not collide).
        #expect(Set(SettingsRegistry.all.map(\.id)).count == SettingsRegistry.all.count)
    }

    @Test func appearanceMigratesFromDarkTheme() throws {
        let dark = try JSONDecoder().decode(Preferences.self, from: Data(#"{"darkTheme":true}"#.utf8))
        #expect(dark.appearance == .dark)
        let system = try JSONDecoder().decode(Preferences.self, from: Data(#"{"darkTheme":false}"#.utf8))
        #expect(system.appearance == .system)
        let explicit = try JSONDecoder().decode(
            Preferences.self,
            from: Data(#"{"darkTheme":true,"appearanceMode":"light"}"#.utf8))
        #expect(explicit.appearance == .light)
        let unknown = try JSONDecoder().decode(
            Preferences.self,
            from: Data(#"{"darkTheme":false,"appearanceMode":"sepia"}"#.utf8))
        #expect(unknown.appearance == .system)
    }

    @Test func densityAndAccentDecodeTolerantly() throws {
        let prefs = try JSONDecoder().decode(
            Preferences.self,
            from: Data(#"{"listDensity":"compact","accentChoice":"teal","thumbnailSize":"huge","controlsAutoHideSeconds":99}"#.utf8))
        #expect(prefs.density == .compact)
        #expect(prefs.accent == .teal)
        #expect(prefs.thumbnails == .medium)
        #expect(prefs.controlsAutoHideSeconds == 30)
        let empty = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
        #expect(empty.density == .regular)
        #expect(empty.accent == .purple)
        #expect(empty.chatLayout == .below)
    }

    @Test func homeSectionsResolveOrderHiddenAndUnknown() {
        #expect(HomeSection.visible(order: [], hidden: []) == HomeSection.allCases)
        let custom = HomeSection.visible(order: ["popular", "bogus", "featured", "popular"],
                                         hidden: ["categories", "nope"])
        #expect(custom.first == .popular)
        #expect(custom[1] == .featured)
        #expect(!custom.contains(.categories))
        #expect(Set(custom).count == custom.count)
        #expect(custom.count == HomeSection.allCases.count - 1)
    }

    @MainActor @Test func diagnosticsLogDedupesAndCaps() {
        let log = DiagnosticsLog(capacity: 3)
        log.record("App", "boom")
        log.record("App", "boom")
        #expect(log.entries.count == 1)
        log.record("App", "  ")
        #expect(log.entries.count == 1)
        for index in 0..<5 { log.record("App", "error \(index)") }
        #expect(log.entries.count == 3)
        #expect(log.entries.last?.message == "error 4")
    }
}
