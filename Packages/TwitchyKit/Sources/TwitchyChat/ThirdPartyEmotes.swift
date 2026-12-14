import Foundation

/// Third-party chat emotes (7TV, BetterTTV, FrankerFaceZ).
///
/// Independent implementation against the providers' public, unauthenticated
/// JSON endpoints. No credentials are sent to these services; the only
/// identifier shared is the public Twitch broadcaster ID needed to fetch a
/// channel's emote set. Parsing is tolerant: unknown fields are ignored and
/// a malformed provider response yields an empty set for that provider
/// rather than failing chat.
public enum EmoteProvider: String, Sendable, CaseIterable {
    case sevenTV = "7TV"
    case betterTTV = "BTTV"
    case frankerFaceZ = "FFZ"
}

public struct ThirdPartyEmote: Sendable, Equatable, Identifiable {
    public var id: String { "\(provider.rawValue):\(providerEmoteID)" }
    public let provider: EmoteProvider
    public let providerEmoteID: String
    /// Chat word that triggers the emote (case-sensitive, as on Twitch).
    public let name: String
    public let animated: Bool
    /// Image URLs keyed by nominal scale (1, 2, 3, 4).
    public let urlsByScale: [Int: URL]
    /// Zero-width emotes overlay the previous emote (7TV flag). Rendering
    /// support is a later milestone; the flag is preserved here.
    public let zeroWidth: Bool

    public init(provider: EmoteProvider, providerEmoteID: String, name: String,
                animated: Bool, urlsByScale: [Int: URL], zeroWidth: Bool = false) {
        self.provider = provider
        self.providerEmoteID = providerEmoteID
        self.name = name
        self.animated = animated
        self.urlsByScale = urlsByScale
        self.zeroWidth = zeroWidth
    }

    /// Best URL for a desired scale: exact match, else the smallest larger
    /// scale, else the largest available.
    public func url(preferredScale: Int = 2) -> URL? {
        if let exact = urlsByScale[preferredScale] { return exact }
        let scales = urlsByScale.keys.sorted()
        if let larger = scales.first(where: { $0 > preferredScale }) { return urlsByScale[larger] }
        return scales.last.flatMap { urlsByScale[$0] }
    }
}

/// Name → emote lookup with explicit precedence. Channel sets override
/// global sets; within the same scope, earlier providers in
/// `providerPriority` win. Twitch native emotes are handled separately by
/// message fragments and always take precedence in rendering.
public struct EmoteCatalog: Sendable, Equatable {
    public private(set) var emotesByName: [String: ThirdPartyEmote] = [:]
    /// Scoped sets retained for the picker/autocomplete (M3): channel
    /// groups first, then global, provider-priority order within scope.
    public private(set) var groups: [EmoteGroup] = []
    /// Every selectable third-party option, de-duplicated by name with
    /// channel scope winning (same precedence as rendering).
    public var options: [ChatEmoteOption] {
        var seen = Set<String>()
        return groups.flatMap(\.options).filter { seen.insert($0.name).inserted }
    }
    /// Catalog restricted to enabled providers (settings toggles, M3).
    /// Applied at render time so toggling takes effect immediately,
    /// and at fetch time so disabled providers are not requested.
    public func filtering(providers: Set<EmoteProvider>) -> EmoteCatalog {
        var copy = EmoteCatalog()
        copy.emotesByName = emotesByName.filter { providers.contains($0.value.provider) }
        copy.groups = groups.filter { group in
            providers.contains { $0.rawValue == group.providerLabel }
        }
        return copy
    }
    public var count: Int { emotesByName.count }
    public init() {}

    public func emote(named name: String) -> ThirdPartyEmote? { emotesByName[name] }

    /// Merge a set into the catalog. Existing entries are kept unless
    /// `overriding` is true (used for channel sets over global sets).
    public mutating func merge(_ emotes: [ThirdPartyEmote], overriding: Bool) {
        for emote in emotes where overriding || emotesByName[emote.name] == nil {
            emotesByName[emote.name] = emote
        }
    }

    /// Build a catalog from scoped sets. `global` sets are applied in
    /// provider-priority order, then `channel` sets override them.
    public static func build(
        global: [EmoteProvider: [ThirdPartyEmote]],
        channel: [EmoteProvider: [ThirdPartyEmote]],
        providerPriority: [EmoteProvider] = [.sevenTV, .betterTTV, .frankerFaceZ]
    ) -> EmoteCatalog {
        var catalog = EmoteCatalog()
        for provider in providerPriority {
            if let set = global[provider] { catalog.merge(set, overriding: false) }
        }
        // Channel sets override globals; among channel providers the
        // highest-priority provider must win, so apply in reverse order
        // with overriding enabled.
        for provider in providerPriority.reversed() {
            if let set = channel[provider] { catalog.merge(set, overriding: true) }
        }
        func group(_ provider: EmoteProvider, _ scope: String,
                   _ sets: [EmoteProvider: [ThirdPartyEmote]]) -> EmoteGroup? {
            guard let set = sets[provider], !set.isEmpty else { return nil }
            var seen = Set<String>()
            let options = set.filter { seen.insert($0.name).inserted }
                .sorted { $0.name.lowercased() < $1.name.lowercased() }
                .map { ChatEmoteOption(name: $0.name, imageURL: $0.url(preferredScale: 2),
                                       providerLabel: provider.rawValue,
                                       scopeLabel: scope, animated: $0.animated) }
            return EmoteGroup(providerLabel: provider.rawValue, scopeLabel: scope, options: options)
        }
        catalog.groups = providerPriority.compactMap { group($0, "Channel", channel) }
            + providerPriority.compactMap { group($0, "Global", global) }
        return catalog
    }

    /// Split chat text into text/emote tokens. Emotes match whole
    /// whitespace-delimited words exactly (case-sensitive), matching how
    /// Twitch chat itself tokenises. Whitespace is preserved in text
    /// tokens so rendering can reproduce spacing.
    public func tokenise(_ text: String) -> [ChatTextToken] {
        guard !emotesByName.isEmpty, !text.isEmpty else {
            return text.isEmpty ? [] : [.text(text)]
        }
        var tokens: [ChatTextToken] = []
        var pendingText = ""
        var word = ""
        func flushWord() {
            guard !word.isEmpty else { return }
            if let emote = emotesByName[word] {
                if !pendingText.isEmpty { tokens.append(.text(pendingText)); pendingText = "" }
                tokens.append(.emote(emote))
            } else {
                pendingText += word
            }
            word = ""
        }
        for character in text {
            if character.isWhitespace {
                flushWord()
                pendingText.append(character)
            } else {
                word.append(character)
            }
        }
        flushWord()
        if !pendingText.isEmpty { tokens.append(.text(pendingText)) }
        return tokens
    }
}

public enum ChatTextToken: Sendable, Equatable {
    case text(String)
    case emote(ThirdPartyEmote)
}

// MARK: - Provider response parsing (pure, unit-testable)

public enum ThirdPartyEmoteParser {
    // 7TV v3: global set and per-user (channel) set share the emote shape.
    private struct SevenTVSet: Decodable {
        struct Emote: Decodable {
            struct Data: Decodable {
                struct Host: Decodable {
                    struct File: Decodable { var name: String; var format: String? }
                    var url: String
                    var files: [File]?
                }
                var animated: Bool?
                var host: Host?
            }
            var id: String
            var name: String
            var flags: Int?
            var data: Data?
        }
        var emotes: [Emote]?
    }
    private struct SevenTVUser: Decodable {
        var emoteSet: SevenTVSet?
        enum CodingKeys: String, CodingKey { case emoteSet = "emote_set" }
    }

    public static func parseSevenTVGlobal(_ data: Data) -> [ThirdPartyEmote] {
        guard let set = try? JSONDecoder().decode(SevenTVSet.self, from: data) else { return [] }
        return sevenTVEmotes(set.emotes ?? [])
    }

    public static func parseSevenTVChannel(_ data: Data) -> [ThirdPartyEmote] {
        guard let user = try? JSONDecoder().decode(SevenTVUser.self, from: data),
              let set = user.emoteSet else { return [] }
        return sevenTVEmotes(set.emotes ?? [])
    }

    private static func sevenTVEmotes(_ emotes: [SevenTVSet.Emote]) -> [ThirdPartyEmote] {
        emotes.compactMap { emote in
            guard let host = emote.data?.host else { return nil }
            let base = host.url.hasPrefix("//") ? "https:" + host.url : host.url
            var urls: [Int: URL] = [:]
            for file in host.files ?? [] {
                // Prefer WebP (animated-capable, widely supported on iOS 17+).
                guard file.format?.uppercased() == "WEBP" || file.name.hasSuffix(".webp") else { continue }
                let scaleText = file.name.split(separator: "x").first.map(String.init) ?? ""
                if let scale = Int(scaleText), let url = URL(string: "\(base)/\(file.name)") {
                    urls[scale] = url
                }
            }
            if urls.isEmpty, let url = URL(string: "\(base)/2x.webp") { urls[2] = url }
            guard !urls.isEmpty else { return nil }
            return ThirdPartyEmote(
                provider: .sevenTV,
                providerEmoteID: emote.id,
                name: emote.name,
                animated: emote.data?.animated ?? false,
                urlsByScale: urls,
                zeroWidth: (emote.flags ?? 0) & 1 != 0
            )
        }
    }

    // BetterTTV cached API.
    private struct BTTVEmote: Decodable {
        var id: String
        var code: String
        var imageType: String?
        var animated: Bool?
    }
    private struct BTTVChannel: Decodable {
        var channelEmotes: [BTTVEmote]?
        var sharedEmotes: [BTTVEmote]?
    }

    public static func parseBetterTTVGlobal(_ data: Data) -> [ThirdPartyEmote] {
        guard let emotes = try? JSONDecoder().decode([BTTVEmote].self, from: data) else { return [] }
        return emotes.map(bttvEmote)
    }

    public static func parseBetterTTVChannel(_ data: Data) -> [ThirdPartyEmote] {
        guard let channel = try? JSONDecoder().decode(BTTVChannel.self, from: data) else { return [] }
        // Shared emotes first so channel emotes win name collisions when
        // merged with overriding semantics by the caller order below.
        return (channel.sharedEmotes ?? []).map(bttvEmote) + (channel.channelEmotes ?? []).map(bttvEmote)
    }

    private static func bttvEmote(_ emote: BTTVEmote) -> ThirdPartyEmote {
        var urls: [Int: URL] = [:]
        for scale in [1, 2, 3] {
            if let url = URL(string: "https://cdn.betterttv.net/emote/\(emote.id)/\(scale)x.webp") {
                urls[scale] = url
            }
        }
        return ThirdPartyEmote(
            provider: .betterTTV,
            providerEmoteID: emote.id,
            name: emote.code,
            animated: emote.animated ?? (emote.imageType == "gif"),
            urlsByScale: urls
        )
    }

    // FrankerFaceZ v1.
    private struct FFZResponse: Decodable {
        struct Set: Decodable {
            struct Emoticon: Decodable {
                var id: Int
                var name: String
                var urls: [String: String]?
                var animated: [String: String]?
            }
            var emoticons: [Emoticon]?
        }
        struct Room: Decodable { var set: Int? }
        var sets: [String: Set]?
        var room: Room?
        var defaultSets: [Int]?
        enum CodingKeys: String, CodingKey {
            case sets, room
            case defaultSets = "default_sets"
        }
    }

    public static func parseFrankerFaceZGlobal(_ data: Data) -> [ThirdPartyEmote] {
        guard let response = try? JSONDecoder().decode(FFZResponse.self, from: data),
              let sets = response.sets else { return [] }
        let wanted = response.defaultSets.map { Set($0.map(String.init)) } ?? Set(sets.keys)
        return sets.filter { wanted.contains($0.key) }.flatMap { ffzEmotes($0.value.emoticons ?? []) }
    }

    public static func parseFrankerFaceZChannel(_ data: Data) -> [ThirdPartyEmote] {
        guard let response = try? JSONDecoder().decode(FFZResponse.self, from: data),
              let sets = response.sets else { return [] }
        if let setID = response.room?.set, let set = sets[String(setID)] {
            return ffzEmotes(set.emoticons ?? [])
        }
        return sets.values.flatMap { ffzEmotes($0.emoticons ?? []) }
    }

    private static func ffzEmotes(_ emoticons: [FFZResponse.Set.Emoticon]) -> [ThirdPartyEmote] {
        emoticons.compactMap { emoticon in
            let source = emoticon.animated ?? emoticon.urls ?? [:]
            var urls: [Int: URL] = [:]
            for (scaleText, raw) in source {
                guard let scale = Int(scaleText) else { continue }
                let absolute = raw.hasPrefix("//") ? "https:" + raw : raw
                if let url = URL(string: absolute) { urls[scale] = url }
            }
            guard !urls.isEmpty else { return nil }
            return ThirdPartyEmote(
                provider: .frankerFaceZ,
                providerEmoteID: String(emoticon.id),
                name: emoticon.name,
                animated: emoticon.animated != nil,
                urlsByScale: urls
            )
        }
    }
}

// MARK: - Fetching with in-memory cache

/// Fetches global + channel emote sets. Each provider fails independently:
/// a provider outage degrades to fewer emotes, never to broken chat.
/// Results are cached in memory per broadcaster for the session.
public actor ThirdPartyEmoteService {
    private var cache: [String: EmoteCatalog] = [:]
    private let session: URLSession

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    public func catalog(broadcasterID: String,
                        providers: Set<EmoteProvider> = Set(EmoteProvider.allCases)) async -> EmoteCatalog {
        let key = broadcasterID + "|" + providers.map(\.rawValue).sorted().joined(separator: ",")
        if let cached = cache[key] { return cached }
        // Disabled providers are not fetched at all (settings toggles).
        async let sevenGlobal = fetchIf(providers.contains(.sevenTV), "https://7tv.io/v3/emote-sets/global", parse: ThirdPartyEmoteParser.parseSevenTVGlobal)
        async let sevenChannel = fetchIf(providers.contains(.sevenTV), "https://7tv.io/v3/users/twitch/\(broadcasterID)", parse: ThirdPartyEmoteParser.parseSevenTVChannel)
        async let bttvGlobal = fetchIf(providers.contains(.betterTTV), "https://api.betterttv.net/3/cached/emotes/global", parse: ThirdPartyEmoteParser.parseBetterTTVGlobal)
        async let bttvChannel = fetchIf(providers.contains(.betterTTV), "https://api.betterttv.net/3/cached/users/twitch/\(broadcasterID)", parse: ThirdPartyEmoteParser.parseBetterTTVChannel)
        async let ffzGlobal = fetchIf(providers.contains(.frankerFaceZ), "https://api.frankerfacez.com/v1/set/global", parse: ThirdPartyEmoteParser.parseFrankerFaceZGlobal)
        async let ffzChannel = fetchIf(providers.contains(.frankerFaceZ), "https://api.frankerfacez.com/v1/room/id/\(broadcasterID)", parse: ThirdPartyEmoteParser.parseFrankerFaceZChannel)
        let catalog = EmoteCatalog.build(
            global: [.sevenTV: await sevenGlobal, .betterTTV: await bttvGlobal, .frankerFaceZ: await ffzGlobal],
            channel: [.sevenTV: await sevenChannel, .betterTTV: await bttvChannel, .frankerFaceZ: await ffzChannel]
        )
        cache[key] = catalog
        return catalog
    }

    private func fetchIf(_ enabled: Bool, _ urlText: String,
                         parse: @Sendable (Data) -> [ThirdPartyEmote]) async -> [ThirdPartyEmote] {
        guard enabled else { return [] }
        return await fetch(urlText, parse: parse)
    }

    private func fetch(_ urlText: String, parse: @Sendable (Data) -> [ThirdPartyEmote]) async -> [ThirdPartyEmote] {
        guard let url = URL(string: urlText) else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return parse(data)
    }
}
