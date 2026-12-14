import Foundation
import Testing
@testable import TwitchyChat
@testable import TwitchyAPI
@testable import TwitchyCore

// M3 chat depth tests. Written, not run in this environment
// (no Swift toolchain); run with `swift test` on a Mac/CI.

private func option(_ name: String, _ provider: String = "7TV") -> ChatEmoteOption {
    ChatEmoteOption(name: name, imageURL: nil, providerLabel: provider, scopeLabel: "Global")
}

@Test func autocompletePrefixMatchingAndRanking() {
    let options = [option("catJAM"), option("catKISS"), option("Cat"), option("dogJAM"),
                   option("catJAM", "BTTV")]
    // Prefix on last word, case-insensitive, de-duplicated by name,
    // shorter names first.
    let result = EmoteAutocomplete.suggestions(for: "hello ca", options: options, recents: [])
    #expect(result.map(\.name) == ["Cat", "catJAM", "catKISS"])
    // Recents rank ahead of length.
    let withRecent = EmoteAutocomplete.suggestions(for: "ca", options: options, recents: ["catKISS"])
    #expect(withRecent.first?.name == "catKISS")
    // Too short / trailing space / exact-only: no strip.
    #expect(EmoteAutocomplete.suggestions(for: "c", options: options, recents: []).isEmpty)
    #expect(EmoteAutocomplete.suggestions(for: "catJAM ", options: options, recents: []).isEmpty)
    #expect(EmoteAutocomplete.suggestions(for: "dogJAM", options: options, recents: []).isEmpty)
}

@Test func autocompleteInsertion() {
    #expect(EmoteAutocomplete.inserting("catJAM", into: "hello ca") == "hello catJAM ")
    #expect(EmoteAutocomplete.inserting("catJAM", into: "") == "catJAM ")
    #expect(EmoteAutocomplete.inserting("catJAM", into: "hello ") == "hello catJAM ")
    #expect(EmoteAutocomplete.inserting("catJAM", into: "hello") == "hello catJAM ")
}

@Test func recentEmotesRecording() {
    var recents: [String] = []
    recents = EmoteAutocomplete.recordingUse(of: "a", in: recents)
    recents = EmoteAutocomplete.recordingUse(of: "b", in: recents)
    recents = EmoteAutocomplete.recordingUse(of: "a", in: recents)
    #expect(recents == ["a", "b"])
    let capped = EmoteAutocomplete.recordingUse(of: "x", in: (0..<50).map { "e\($0)" })
    #expect(capped.count == 40 && capped.first == "x")
}

@Test func pickerSearchFilter() {
    let options = [option("catJAM"), option("RainTime"), option("catKISS")]
    #expect(EmoteAutocomplete.filtered(options, query: "cat").count == 2)
    #expect(EmoteAutocomplete.filtered(options, query: "  ").count == 3)
    #expect(EmoteAutocomplete.filtered(options, query: "zzz").isEmpty)
}

@Test func replyPayloadEncoding() throws {
    let reply = TwitchAPIClient.ChatSendBody(
        broadcasterId: "1", senderId: "2", message: "hi", replyParentMessageId: "msg-9")
    let json = String(decoding: try JSONCoding.encoder().encode(reply), as: UTF8.self)
    #expect(json.contains("\"reply_parent_message_id\":\"msg-9\""))
    #expect(json.contains("\"broadcaster_id\":\"1\""))
    let plain = TwitchAPIClient.ChatSendBody(broadcasterId: "1", senderId: "2", message: "hi")
    let plainJSON = String(decoding: try JSONCoding.encoder().encode(plain), as: UTF8.self)
    #expect(!plainJSON.contains("reply_parent_message_id"))
}

@Test func providerToggleFiltering() {
    func emote(_ provider: EmoteProvider, _ name: String) -> ThirdPartyEmote {
        ThirdPartyEmote(provider: provider, providerEmoteID: name, name: name,
                        animated: false, urlsByScale: [2: URL(string: "https://example.com/\(name).webp")!])
    }
    let catalog = EmoteCatalog.build(
        global: [.sevenTV: [emote(.sevenTV, "catJAM")], .betterTTV: [emote(.betterTTV, "SourPls")]],
        channel: [.frankerFaceZ: [emote(.frankerFaceZ, "ZreknarF")]])
    #expect(catalog.count == 3)
    #expect(catalog.groups.map(\.title) == ["FFZ · Channel", "7TV · Global", "BTTV · Global"])
    let filtered = catalog.filtering(providers: [.sevenTV])
    #expect(filtered.count == 1)
    #expect(filtered.emote(named: "catJAM") != nil)
    #expect(filtered.emote(named: "SourPls") == nil)
    #expect(filtered.groups.map(\.title) == ["7TV · Global"])
    #expect(filtered.options.map(\.name) == ["catJAM"])
}

@Test func preferencesM3DefaultsAndTolerantDecode() throws {
    // JSON saved before M3 keys existed decodes with defaults.
    let old = Data(#"{"darkTheme":false,"chatFontSize":16}"#.utf8)
    let prefs = try JSONDecoder().decode(Preferences.self, from: old)
    #expect(prefs.sevenTVEmotes && prefs.betterTTVEmotes && prefs.frankerFaceZEmotes)
    #expect(prefs.chatEmoteSize == 24 && prefs.chatBadgeSize == 17)
    #expect(prefs.recentEmotes.isEmpty && prefs.animatedEmotes)
    // Out-of-range sizes clamp instead of breaking layout.
    let wild = Data(#"{"chatEmoteSize":500,"chatBadgeSize":1,"sevenTVEmotes":false,"recentEmotes":["catJAM"]}"#.utf8)
    let clamped = try JSONDecoder().decode(Preferences.self, from: wild)
    #expect(clamped.chatEmoteSize == 48 && clamped.chatBadgeSize == 10)
    #expect(!clamped.sevenTVEmotes && clamped.recentEmotes == ["catJAM"])
    // Round-trip preserves M3 fields.
    var custom = Preferences()
    custom.betterTTVEmotes = false; custom.chatEmoteSize = 30
    custom.recentEmotes = ["RainTime", "catJAM"]
    let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(custom))
    #expect(restored == custom)
}

@Test func sevenTVCosmeticsParsing() {
    let embedded = Data(#"""
    {"user":{"style":{"color":4281545525,"paint_id":"p1","badge_id":"b1",
      "paint":{"id":"p1","data":{"stops":[{"at":0,"color":4278190335},{"at":1,"color":65535}]}},
      "badge":{"id":"b1","name":"Supporter","data":{"host":{"url":"//cdn.7tv.app/badge/b1",
        "files":[{"name":"1x.webp"},{"name":"2x.webp"}]}}}}}}
    """#.utf8)
    let cosmetics = SevenTVCosmeticsParser.parse(embedded)
    #expect(cosmetics?.badgeImageURL?.absoluteString == "https://cdn.7tv.app/badge/b1/2x.webp")
    #expect(cosmetics?.badgeName == "Supporter")
    #expect(cosmetics?.paintStops.count == 2)
    #expect(cosmetics?.hasPaint == true)
    // IDs + colour only: CDN fallback badge, solid paint.
    let idsOnly = Data(#"{"user":{"style":{"color":255,"badge_id":"b2"}}}"#.utf8)
    let fallback = SevenTVCosmeticsParser.parse(idsOnly)
    #expect(fallback?.badgeImageURL?.absoluteString == "https://cdn.7tv.app/badge/b2/2x.webp")
    #expect(fallback?.hasPaint == true)
    // No style / malformed: nil, never a crash.
    #expect(SevenTVCosmeticsParser.parse(Data("{}".utf8)) == nil)
    #expect(SevenTVCosmeticsParser.parse(Data("nope".utf8)) == nil)
}
