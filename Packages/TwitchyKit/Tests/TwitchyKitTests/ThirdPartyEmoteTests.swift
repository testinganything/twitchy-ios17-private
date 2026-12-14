import Foundation
import Testing
@testable import TwitchyChat

@Test func parsesSevenTVGlobalSet() {
    let json = """
    {"emotes":[{"id":"abc","name":"catJAM","flags":0,"data":{"animated":true,
      "host":{"url":"//cdn.7tv.app/emote/abc","files":[
        {"name":"1x.webp","format":"WEBP"},{"name":"2x.webp","format":"WEBP"},
        {"name":"2x.avif","format":"AVIF"}]}}}]}
    """
    let emotes = ThirdPartyEmoteParser.parseSevenTVGlobal(Data(json.utf8))
    #expect(emotes.count == 1)
    #expect(emotes.first?.name == "catJAM")
    #expect(emotes.first?.animated == true)
    #expect(emotes.first?.url(preferredScale: 2)?.absoluteString == "https://cdn.7tv.app/emote/abc/2x.webp")
    #expect(emotes.first?.zeroWidth == false)
}

@Test func parsesSevenTVChannelSetAndZeroWidthFlag() {
    let json = """
    {"emote_set":{"emotes":[{"id":"xyz","name":"RainTime","flags":1,"data":{"animated":false,
      "host":{"url":"//cdn.7tv.app/emote/xyz","files":[{"name":"1x.webp","format":"WEBP"}]}}}]}}
    """
    let emotes = ThirdPartyEmoteParser.parseSevenTVChannel(Data(json.utf8))
    #expect(emotes.first?.zeroWidth == true)
    // Missing set (channel has no 7TV account) parses to empty, not error.
    #expect(ThirdPartyEmoteParser.parseSevenTVChannel(Data("{}".utf8)).isEmpty)
}

@Test func parsesBetterTTVGlobalAndChannel() {
    let global = #"[{"id":"g1","code":"PepeHands","imageType":"png","animated":false}]"#
    let emotes = ThirdPartyEmoteParser.parseBetterTTVGlobal(Data(global.utf8))
    #expect(emotes.first?.name == "PepeHands")
    #expect(emotes.first?.url(preferredScale: 3)?.absoluteString == "https://cdn.betterttv.net/emote/g1/3x.webp")

    let channel = #"{"channelEmotes":[{"id":"c1","code":"wave","imageType":"gif","animated":true}],"sharedEmotes":[{"id":"s1","code":"wave","imageType":"png"}]}"#
    let channelEmotes = ThirdPartyEmoteParser.parseBetterTTVChannel(Data(channel.utf8))
    #expect(channelEmotes.count == 2)
    #expect(channelEmotes.last?.providerEmoteID == "c1") // channel after shared
}

@Test func parsesFrankerFaceZGlobalAndChannel() {
    let global = """
    {"default_sets":[3],"sets":{"3":{"emoticons":[
      {"id":42,"name":"ZreknarF","urls":{"1":"//cdn.frankerfacez.com/emote/42/1","2":"//cdn.frankerfacez.com/emote/42/2"}}]},
      "9":{"emoticons":[{"id":7,"name":"Other","urls":{"1":"//x/1"}}]}}}
    """
    let emotes = ThirdPartyEmoteParser.parseFrankerFaceZGlobal(Data(global.utf8))
    #expect(emotes.map(\.name) == ["ZreknarF"]) // non-default set excluded
    #expect(emotes.first?.url(preferredScale: 2)?.absoluteString == "https://cdn.frankerfacez.com/emote/42/2")

    let room = #"{"room":{"set":5},"sets":{"5":{"emoticons":[{"id":9,"name":"CatBag","urls":{"1":"//cdn.frankerfacez.com/emote/9/1"},"animated":{"1":"//cdn.frankerfacez.com/emote/9/animated/1"}}]}}}"#
    let channelEmotes = ThirdPartyEmoteParser.parseFrankerFaceZChannel(Data(room.utf8))
    #expect(channelEmotes.first?.animated == true)
    #expect(channelEmotes.first?.url(preferredScale: 1)?.absoluteString.contains("animated") == true)
}

@Test func malformedProviderDataYieldsEmptySet() {
    let junk = Data("not json".utf8)
    #expect(ThirdPartyEmoteParser.parseSevenTVGlobal(junk).isEmpty)
    #expect(ThirdPartyEmoteParser.parseBetterTTVGlobal(junk).isEmpty)
    #expect(ThirdPartyEmoteParser.parseFrankerFaceZGlobal(junk).isEmpty)
}

@Test func catalogPrecedenceChannelOverGlobalProviderOrder() {
    func emote(_ provider: EmoteProvider, _ id: String) -> ThirdPartyEmote {
        ThirdPartyEmote(provider: provider, providerEmoteID: id, name: "wave",
                        animated: false, urlsByScale: [1: URL(string: "https://example.com/\(id)")!])
    }
    let catalog = EmoteCatalog.build(
        global: [.sevenTV: [emote(.sevenTV, "g7")], .betterTTV: [emote(.betterTTV, "gb")]],
        channel: [.frankerFaceZ: [emote(.frankerFaceZ, "cf")], .betterTTV: [emote(.betterTTV, "cb")]]
    )
    // Channel beats global; within channel, BTTV outranks FFZ by default priority.
    #expect(catalog.emote(named: "wave")?.providerEmoteID == "cb")
}

@Test func tokeniseMatchesWholeWordsOnly() {
    var catalog = EmoteCatalog()
    catalog.merge([ThirdPartyEmote(provider: .sevenTV, providerEmoteID: "1", name: "catJAM",
                                   animated: true, urlsByScale: [1: URL(string: "https://example.com/1")!])],
                  overriding: false)
    let tokens = catalog.tokenise("hello catJAM catJAM! CATJAM catJAM")
    // "catJAM!" and "CATJAM" must not match.
    let emoteCount = tokens.filter { if case .emote = $0 { true } else { false } }.count
    #expect(emoteCount == 2)
    #expect(tokens.first == .text("hello "))
    #expect(catalog.tokenise("").isEmpty)
    #expect(EmoteCatalog().tokenise("plain text") == [.text("plain text")])
}

@Test func emoteURLScaleSelection() {
    let emote = ThirdPartyEmote(provider: .betterTTV, providerEmoteID: "x", name: "x",
                                animated: false,
                                urlsByScale: [1: URL(string: "https://e/1")!, 3: URL(string: "https://e/3")!])
    #expect(emote.url(preferredScale: 2)?.absoluteString == "https://e/3") // smallest larger
    #expect(emote.url(preferredScale: 4)?.absoluteString == "https://e/3") // largest available
}
