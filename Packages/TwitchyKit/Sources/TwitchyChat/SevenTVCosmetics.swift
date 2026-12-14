import Foundation

/// 7TV user cosmetics (badge + name paint), M3.
///
/// Fetched per chatter from the public, unauthenticated
/// `GET https://7tv.io/v3/users/twitch/{twitchUserID}` endpoint — the
/// same endpoint already used for the channel emote set. Only the
/// public Twitch user ID is shared; no credentials.
///
/// Honest limitation: the REST user payload reliably carries the
/// equipped cosmetic IDs and style colour, but full paint/badge
/// *definitions* are primarily distributed over 7TV's event API
/// (cosmetic.create), which this client does not subscribe to.
/// Parsing is therefore tolerant and layered:
///  1. embedded definition objects, when present, are used in full
///     (gradient stops / badge host files);
///  2. otherwise the badge image falls back to the 7TV badge CDN
///     pattern and the paint falls back to the style colour.
/// Any failure yields nil cosmetics; chat rendering is unaffected.
public struct SevenTVCosmetics: Sendable, Equatable {
    public struct PaintStop: Sendable, Equatable {
        /// Packed RGBA integer as sent by 7TV (0xRRGGBBAA), when present.
        public var rgba: Int?
        public var position: Double
        public init(rgba: Int?, position: Double) { self.rgba = rgba; self.position = position }
        public var red: Double { Double(((rgba ?? 0) >> 24) & 0xFF) / 255 }
        public var green: Double { Double(((rgba ?? 0) >> 16) & 0xFF) / 255 }
        public var blue: Double { Double(((rgba ?? 0) >> 8) & 0xFF) / 255 }
    }
    public var badgeID: String?
    public var badgeImageURL: URL?
    public var badgeName: String?
    public var paintID: String?
    /// Gradient stops when a definition was embedded; empty otherwise.
    public var paintStops: [PaintStop] = []
    /// Solid style colour (packed RGBA) fallback.
    public var styleColorRGBA: Int?
    public var hasPaint: Bool { paintStops.count >= 2 || styleColorRGBA != nil }
    public init() {}
}

public enum SevenTVCosmeticsParser {
    private struct Response: Decodable {
        struct Style: Decodable {
            var color: Int?
            var paintId: String?
            var badgeId: String?
            var paint: Paint?
            var badge: Badge?
            enum CodingKeys: String, CodingKey {
                case color, paint, badge
                case paintId = "paint_id"
                case badgeId = "badge_id"
            }
        }
        struct Paint: Decodable {
            struct Data: Decodable {
                struct Stop: Decodable { var at: Double?; var color: Int? }
                var stops: [Stop]?
                var color: Int?
            }
            var id: String?
            var data: Data?
        }
        struct Badge: Decodable {
            struct Data: Decodable {
                struct Host: Decodable {
                    struct File: Decodable { var name: String }
                    var url: String
                    var files: [File]?
                }
                var host: Host?
            }
            var id: String?
            var name: String?
            var data: Data?
        }
        struct User: Decodable { var style: Style? }
        var user: User?
        var style: Style?
    }

    public static func parse(_ data: Data) -> SevenTVCosmetics? {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let style = response.user?.style ?? response.style else { return nil }
        var cosmetics = SevenTVCosmetics()
        cosmetics.styleColorRGBA = style.color
        cosmetics.paintID = style.paintId ?? style.paint?.id
        cosmetics.badgeID = style.badgeId ?? style.badge?.id
        cosmetics.badgeName = style.badge?.name
        if let stops = style.paint?.data?.stops, stops.count >= 2 {
            cosmetics.paintStops = stops.map {
                SevenTVCosmetics.PaintStop(rgba: $0.color, position: $0.at ?? 0)
            }.sorted { $0.position < $1.position }
        }
        if let host = style.badge?.data?.host {
            let base = host.url.hasPrefix("//") ? "https:" + host.url : host.url
            let file = host.files?.first(where: { $0.name.hasPrefix("2x") })?.name
                ?? host.files?.first?.name ?? "2x.webp"
            cosmetics.badgeImageURL = URL(string: "\(base)/\(file)")
        } else if let badgeID = cosmetics.badgeID {
            // 7TV badge CDN pattern (definition not embedded in REST).
            cosmetics.badgeImageURL = URL(string: "https://cdn.7tv.app/badge/\(badgeID)/2x.webp")
        }
        guard cosmetics.badgeID != nil || cosmetics.hasPaint else { return nil }
        return cosmetics
    }
}

/// Per-user cosmetics cache. Failures (including "user has no 7TV
/// account", a 404) are cached as nil for the session so a busy chat
/// does not refetch the same chatter repeatedly. Concurrent requests
/// for one user share a single fetch.
public actor SevenTVCosmeticsService {
    private var cache: [String: SevenTVCosmetics?] = [:]
    private var inFlight: [String: Task<SevenTVCosmetics?, Never>] = [:]
    private let session: URLSession
    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    public func cosmetics(twitchUserID: String) async -> SevenTVCosmetics? {
        if let cached = cache[twitchUserID] { return cached }
        if let task = inFlight[twitchUserID] { return await task.value }
        let session = self.session
        let task = Task<SevenTVCosmetics?, Never> {
            guard let url = URL(string: "https://7tv.io/v3/users/twitch/\(twitchUserID)") else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return SevenTVCosmeticsParser.parse(data)
        }
        inFlight[twitchUserID] = task
        let result = await task.value
        inFlight[twitchUserID] = nil
        // Bound the cache; cosmetics are decorative.
        if cache.count > 500 { cache.removeAll() }
        cache[twitchUserID] = result
        return result
    }
}
