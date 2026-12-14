import Foundation
import Testing
@testable import TwitchyChat
import TwitchyAPI
import TwitchyCore

private func decodeMessage(_ json: String) throws -> ChatMessage {
    try JSONCoding.decoder().decode(ChatMessage.self, from: Data(json.utf8))
}

private let fullMessageJSON = """
{"broadcaster_user_id":"1","broadcaster_user_login":"chan","broadcaster_user_name":"Chan",
 "chatter_user_id":"2","chatter_user_login":"viewer","chatter_user_name":"Viewer",
 "message_id":"msg-1","color":"#FF0000","badges":[{"set_id":"subscriber","id":"12","info":"12"}],
 "message_type":"channel_points_highlighted","channel_points_custom_reward_id":"reward-9",
 "cheer":{"bits":100},
 "reply":{"parent_message_id":"msg-0","parent_message_body":"earlier","parent_user_id":"3",
          "parent_user_name":"Other","parent_user_login":"other","thread_message_id":"msg-0",
          "thread_user_id":"3","thread_user_name":"Other","thread_user_login":"other"},
 "message":{"text":"@nick Cheer100 Kappa catJAM","fragments":[
   {"type":"mention","text":"@nick","mention":{"user_id":"4","user_login":"nick","user_name":"Nick"}},
   {"type":"text","text":" "},
   {"type":"cheermote","text":"Cheer100","cheermote":{"prefix":"Cheer","bits":100,"tier":1}},
   {"type":"text","text":" "},
   {"type":"emote","text":"Kappa","emote":{"id":"25","emote_set_id":"0","owner_id":"0","format":["static"]}},
   {"type":"text","text":" catJAM"}]}}
"""

@Test func decodesFullEventSubMessage() throws {
    let message = try decodeMessage(fullMessageJSON)
    #expect(message.id == "msg-1")
    #expect(message.chatterUserId == "2")
    #expect(message.broadcasterUserLogin == "chan")
    #expect(message.messageType == "channel_points_highlighted")
    #expect(message.isHighlighted)
    #expect(message.channelPointsCustomRewardId == "reward-9")
    #expect(message.cheer?.bits == 100)
    #expect(message.reply?.parentMessageId == "msg-0")
    #expect(message.reply?.parentUserLogin == "other")
    #expect(message.deleted == false)
    #expect(message.message.fragments[0].mention?.userLogin == "nick")
    #expect(message.message.fragments[2].cheermote?.bits == 100)
    #expect(message.message.fragments[4].emote?.id == "25")
}

@Test func decodesLegacyMinimalMessage() throws {
    // Pre-M2 payload shape (fixtures): new fields absent -> nil, no throw.
    let message = try decodeMessage("""
    {"chatter_user_name":"luna","chatter_user_login":"luna","message_id":"m1","color":"",
     "badges":[],"message":{"text":"hi","fragments":[{"type":"text","text":"hi"}]}}
    """)
    #expect(message.messageType == nil)
    #expect(message.cheer == nil)
    #expect(message.reply == nil)
    #expect(message.serverTimestamp == nil)
    #expect(message.deleted == false)
}

@Test func envelopeCarriesServerTimestampAndDiscriminatesDelete() throws {
    let notification = """
    {"metadata":{"message_id":"e1","message_type":"notification",
                 "message_timestamp":"2026-12-14T20:31:05.123456789Z"},
     "payload":{"subscription":{"type":"channel.chat.message","status":"enabled"},
                "event":\(fullMessageJSON)}}
    """
    let envelope = try JSONCoding.decoder().decode(EventSubEnvelope.self, from: Data(notification.utf8))
    #expect(envelope.payload.event?.messageId == "msg-1")
    #expect(envelope.metadata.timestamp != nil)

    let deletion = """
    {"metadata":{"message_id":"e2","message_type":"notification",
                 "message_timestamp":"2026-12-14T20:32:00Z"},
     "payload":{"subscription":{"type":"channel.chat.message_delete","status":"enabled"},
                "event":{"broadcaster_user_id":"1","target_user_id":"2",
                         "target_user_login":"viewer","target_user_name":"Viewer",
                         "message_id":"msg-1"}}}
    """
    let deleteEnvelope = try JSONCoding.decoder().decode(EventSubEnvelope.self, from: Data(deletion.utf8))
    #expect(deleteEnvelope.payload.event == nil)
    #expect(deleteEnvelope.payload.deleteEvent?.messageId == "msg-1")

    let clear = """
    {"metadata":{"message_id":"e3","message_type":"notification",
                 "message_timestamp":"2026-12-14T20:33:00Z"},
     "payload":{"subscription":{"type":"channel.chat.clear_user_messages","status":"enabled"},
                "event":{"broadcaster_user_id":"1","target_user_id":"2",
                         "target_user_login":"viewer","target_user_name":"Viewer"}}}
    """
    let clearEnvelope = try JSONCoding.decoder().decode(EventSubEnvelope.self, from: Data(clear.utf8))
    #expect(clearEnvelope.payload.clearEvent?.targetUserId == "2")
}

@MainActor @Test func deleteAndClearMarkMessagesDeleted() throws {
    let controller = ChatController()
    var first = try decodeMessage(fullMessageJSON)
    first.serverTimestamp = nil
    controller.append(first)
    var second = try decodeMessage(fullMessageJSON.replacingOccurrences(of: "msg-1", with: "msg-2"))
    second.chatterUserId = "99"; second.chatterUserLogin = "someoneelse"
    controller.append(second)

    controller.applyDelete(messageId: "msg-1")
    #expect(controller.messages[0].deleted)
    #expect(controller.messages[1].deleted == false)

    controller.applyClear(targetUserId: "99", targetLogin: nil)
    #expect(controller.messages[1].deleted)

    controller.applyDelete(messageId: "unknown") // no crash, no change
    #expect(controller.messages.count == 2)
}

@Test func tokeniserUnifiesFragmentKinds() throws {
    let message = try decodeMessage(fullMessageJSON)
    var catalog = EmoteCatalog()
    catalog.merge([ThirdPartyEmote(provider: .sevenTV, providerEmoteID: "x", name: "catJAM",
                                   animated: true, urlsByScale: [2: URL(string: "https://cdn/2x.webp")!])],
                  overriding: false)
    let tokens = ChatTokeniser.tokens(for: message, catalog: catalog, emotesEnabled: true)
    #expect(tokens.contains(.mention(login: "nick", name: "Nick")))
    #expect(tokens.contains(.cheer(prefix: "Cheer", bits: 100, tier: 1)))
    #expect(tokens.contains(.twitchEmote(id: "25", name: "Kappa")))
    #expect(tokens.contains { if case .thirdPartyEmote(let emote) = $0 { return emote.name == "catJAM" }; return false })

    // Emotes off: single plain-text token (previous behaviour).
    let plain = ChatTokeniser.tokens(for: message, catalog: catalog, emotesEnabled: false)
    #expect(plain == [.text("@nick Cheer100 Kappa catJAM")])
}

@Test func usernameColourFallbackAndContrastClamp() {
    // Deterministic fallback: same login, same colour, every launch.
    #expect(ChatColour.fallback(login: "Viewer") == ChatColour.fallback(login: "viewer"))
    // Invalid/empty server colour uses fallback.
    #expect(ChatColour.usernameColour(serverColour: "", login: "viewer", darkBackground: true)
            == ChatColour.clamped(ChatColour.fallback(login: "viewer"), darkBackground: true))
    // Near-black on dark background is lightened; near-white on light darkened.
    let dark = ChatColour.usernameColour(serverColour: "#000000", login: "x", darkBackground: true)
    #expect(dark.luminance >= 0.18)
    let light = ChatColour.usernameColour(serverColour: "#FFFFFF", login: "x", darkBackground: false)
    #expect(light.luminance <= 0.35)
    // Already-readable colour is unchanged.
    let red = ChatColour.parse("#FF0000")!
    #expect(ChatColour.clamped(red, darkBackground: true) == red)
}

@Test func timestampParsingAndFormatting() {
    #expect(ChatTimestamp.parse("2026-12-14T20:31:05Z") != nil)
    #expect(ChatTimestamp.parse("2026-12-14T20:31:05.123Z") != nil)
    #expect(ChatTimestamp.parse("not a date") == nil)
    let date = ChatTimestamp.parse("2026-12-14T20:31:05Z")!
    let utc = TimeZone(secondsFromGMT: 0)!
    let short = ChatTimestamp.format(date, style: .short, timeZone: utc,
                                     locale: Locale(identifier: "en_GB"))
    let seconds = ChatTimestamp.format(date, style: .withSeconds, timeZone: utc,
                                       locale: Locale(identifier: "en_GB"))
    #expect(short.contains("20:31"))
    #expect(seconds.contains("20:31:05"))
}

@Test func filtersAndMentions() throws {
    let message = try decodeMessage(fullMessageJSON)
    #expect(ChatFilter().isVisible(message)) // empty filter: no change
    #expect(ChatFilter(keywords: ["kappa"]).isVisible(message) == false)
    #expect(ChatFilter(keywords: ["  "]).isVisible(message))
    #expect(ChatFilter(ignoredLogins: ["VIEWER"]).isVisible(message) == false)
    #expect(ChatFilter(ignoredLogins: ["other"]).isVisible(message))

    #expect(ChatMention.mentionsOwnLogin(message, ownLogin: "nick"))
    #expect(ChatMention.mentionsOwnLogin(message, ownLogin: "someone") == false)
    #expect(ChatMention.mentionsOwnLogin(message, ownLogin: nil) == false)
    #expect(ChatMention.mentionsOwnLogin(message, ownLogin: "viewer") == false) // own message
}

@Test func cheermoteTierSelection() throws {
    let json = """
    {"prefix":"Cheer","type":"global_first_party","tiers":[
      {"min_bits":1,"id":"1","color":"#979797","images":{"dark":{"animated":{"1":"https://x/1a.gif","2":"https://x/1a2.gif"},"static":{"1":"https://x/1s.png"}}}},
      {"min_bits":100,"id":"100","color":"#9c3ee8","images":{"dark":{"animated":{"1":"https://x/100a.gif"},"static":{"1":"https://x/100s.png"}}}}]}
    """
    let cheermote = try JSONCoding.decoder().decode(Cheermote.self, from: Data(json.utf8))
    #expect(cheermote.imageURL(bits: 100)?.absoluteString == "https://x/100a.gif")
    #expect(cheermote.imageURL(bits: 50)?.absoluteString == "https://x/1a2.gif")
}

@Test func preferencesDecodeOldJSON() throws {
    // JSON written before M2 preference keys existed.
    let old = """
    {"darkTheme":false,"showChat":true,"chatFontSize":17,"timestamps":true,
     "emotes":true,"autoscroll":false,"reduceMotion":true,
     "preferredQuality":"720p","autoplay":true,"pictureInPicture":false,
     "retryPlayback":false}
    """
    let prefs = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
    #expect(prefs.darkTheme == false)
    #expect(prefs.chatFontSize == 17)
    #expect(prefs.chatTimestampFormat == "short")
    #expect(prefs.chatMentionHighlight == true)
    #expect(prefs.chatKeywordFilters.isEmpty)
    #expect(prefs.chatIgnoredUsers.isEmpty)

    // Round-trip keeps new values.
    var updated = Preferences()
    updated.chatKeywordFilters = ["spoiler"]
    updated.chatTimestampFormat = "withSeconds"
    let decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(updated))
    #expect(decoded == updated)
}
