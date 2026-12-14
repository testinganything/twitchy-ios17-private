import Foundation
import Observation
import TwitchyCore
import TwitchyAPI

/// One `channel.chat.message` EventSub event.
///
/// All fields beyond the original subset are optional so older payloads
/// (fixtures, cached JSON) still decode; missing values mean "not sent by
/// Twitch", never a fabricated default. `serverTimestamp` is not part of
/// the event body: the controller fills it from the envelope metadata
/// (`message_timestamp`), which is Twitch's send time, unlike local
/// receipt time. `isDeleted` is local state set when a delete/clear event
/// is applied; it is never sent by Twitch in a message event.
public struct ChatMessage: Codable, Sendable, Identifiable {
    public var id: String { messageId }
    public var broadcasterUserId: String?
    public var broadcasterUserLogin: String?
    public var broadcasterUserName: String?
    public var chatterUserId: String?
    public var chatterUserName: String
    public var chatterUserLogin: String
    public var color: String
    public var messageId: String
    public var message: Message
    public var badges: [Badge]
    /// Twitch `message_type`: text, channel_points_highlighted,
    /// channel_points_sub_only, user_intro, power_ups_message_effect,
    /// power_ups_gigantified_emote. Kept as the raw string so new types
    /// degrade to plain rendering instead of failing decode.
    public var messageType: String?
    public var cheer: Cheer?
    public var reply: Reply?
    public var channelPointsCustomRewardId: String?
    public var serverTimestamp: Date?
    public var isDeleted: Bool?
    public var deleted: Bool { isDeleted == true }
    public var isHighlighted: Bool { messageType == "channel_points_highlighted" }

    public struct Message: Codable, Sendable { public var text: String; public var fragments: [Fragment] }
    public struct Fragment: Codable, Sendable {
        public var type: String; public var text: String
        public var emote: Emote?; public var cheermote: Cheermote?; public var mention: Mention?
        public struct Emote: Codable, Sendable {
            public var id: String; public var emoteSetId: String?; public var ownerId: String?; public var format: [String]?
        }
        public struct Cheermote: Codable, Sendable { public var prefix: String; public var bits: Int; public var tier: Int }
        public struct Mention: Codable, Sendable { public var userId: String; public var userLogin: String; public var userName: String }
    }
    public struct Badge: Codable, Sendable { public var setId: String; public var id: String; public var info: String }
    public struct Cheer: Codable, Sendable { public var bits: Int }
    public struct Reply: Codable, Sendable {
        public var parentMessageId: String; public var parentMessageBody: String
        public var parentUserId: String; public var parentUserName: String; public var parentUserLogin: String
        public var threadMessageId: String?; public var threadUserId: String?
        public var threadUserName: String?; public var threadUserLogin: String?
    }
}

/// `channel.chat.message_delete` event body.
public struct ChatMessageDeleteEvent: Codable, Sendable {
    public var broadcasterUserId: String?
    public var targetUserId: String?
    public var targetUserLogin: String?
    public var targetUserName: String?
    public var messageId: String
}

/// `channel.chat.clear` (whole chat) and `channel.chat.clear_user_messages`
/// (one user; target fields present) event bodies.
public struct ChatClearEvent: Codable, Sendable {
    public var broadcasterUserId: String?
    public var targetUserId: String?
    public var targetUserLogin: String?
    public var targetUserName: String?
}

public struct EventSubEnvelope: Decodable, Sendable {
    public var metadata: Metadata; public var payload: Payload
    public struct Metadata: Decodable, Sendable {
        public var messageId: String; public var messageType: String; public var messageTimestamp: String
        /// Parsed `message_timestamp` (RFC 3339, fractional seconds optional).
        public var timestamp: Date? { ChatTimestamp.parse(messageTimestamp) }
    }
    /// Discriminated by subscription type. The `event` key carries a
    /// different shape per type, so each shape is attempted independently;
    /// an unrecognised event decodes to all-nil instead of failing the
    /// whole envelope (which would drop the connection).
    public struct Payload: Decodable, Sendable {
        public var session: Session?
        public var subscription: Subscription?
        public var event: ChatMessage?
        public var deleteEvent: ChatMessageDeleteEvent?
        public var clearEvent: ChatClearEvent?
        enum CodingKeys: String, CodingKey { case session, subscription, event }
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            session = try container.decodeIfPresent(Session.self, forKey: .session)
            subscription = try container.decodeIfPresent(Subscription.self, forKey: .subscription)
            switch subscription?.type {
            case "channel.chat.message_delete":
                deleteEvent = try? container.decode(ChatMessageDeleteEvent.self, forKey: .event)
            case "channel.chat.clear", "channel.chat.clear_user_messages":
                clearEvent = try? container.decode(ChatClearEvent.self, forKey: .event)
            default:
                // channel.chat.message and anything unknown: only accept
                // it as a chat message if it fully decodes as one.
                event = try? container.decode(ChatMessage.self, forKey: .event)
            }
        }
    }
    public struct Session: Decodable, Sendable { public var id: String; public var keepaliveTimeoutSeconds: Int?; public var reconnectUrl: String? }
    public struct Subscription: Decodable, Sendable { public var type: String?; public var status: String? }
}
public enum EventSubPolicy {
    public static func reconnectURL(_ text: String) throws -> URL {
        guard let url = URL(string: text), url.scheme == "wss", url.host == "eventsub.wss.twitch.tv", url.user == nil, url.password == nil else { throw ClientError.invalidURL }; return url
    }
    public static func backoff(attempt: Int) -> Double { min(30, pow(2, Double(min(attempt, 5)))) }
}
@MainActor @Observable public final class ChatController {
    public private(set) var messages: [ChatMessage] = []
    public private(set) var status = "Disconnected"
    public private(set) var error: String?
    public private(set) var badgeImages: [String: URL] = [:]
    /// 7TV/BTTV/FFZ emotes for the connected channel (empty until loaded).
    public private(set) var emoteCatalog = EmoteCatalog()
    /// Helix cheermotes by lowercased prefix (empty until loaded).
    public private(set) var cheermotes: [String: Cheermote] = [:]
    public func cheermoteImage(prefix: String, bits: Int) -> URL? {
        cheermotes[prefix.lowercased()]?.imageURL(bits: bits)
    }
    /// Twitch native emote options for autocomplete/picker (M3):
    /// channel scope first, then global. Rendering of Twitch emotes
    /// still uses message fragments; this list is composer-only.
    public private(set) var twitchEmoteGroups: [EmoteGroup] = []
    /// All composer options: Twitch, third-party (toggle-filtered by
    /// the caller via catalog), cheermote prefixes.
    public var composerOptions: [ChatEmoteOption] {
        var seen = Set<String>()
        let twitch = twitchEmoteGroups.flatMap(\.options)
        let cheer = cheermotes.values.sorted { $0.prefix < $1.prefix }.map {
            ChatEmoteOption(name: $0.prefix, imageURL: $0.imageURL(bits: 100),
                            providerLabel: "Cheermote", scopeLabel: "Global")
        }
        return (twitch + emoteCatalog.options + cheer)
            .filter { seen.insert($0.name).inserted }
    }
    public var composerGroups: [EmoteGroup] {
        twitchEmoteGroups + emoteCatalog.groups
    }
    /// 7TV cosmetics by Twitch user ID, filled lazily as chatters
    /// appear. Missing key = not fetched yet; nil value = none/failed.
    public private(set) var cosmetics: [String: SevenTVCosmetics?] = [:]
    private let cosmeticsService = SevenTVCosmeticsService()
    private var cosmeticsRequested: Set<String> = []
    public func loadCosmeticsIfNeeded(twitchUserID: String?) {
        guard let twitchUserID, !twitchUserID.isEmpty,
              !cosmeticsRequested.contains(twitchUserID) else { return }
        cosmeticsRequested.insert(twitchUserID)
        Task { [weak self] in
            let result = await self?.cosmeticsService.cosmetics(twitchUserID: twitchUserID)
            guard let self else { return }
            cosmetics[twitchUserID] = result ?? nil
        }
    }
    private let emoteService = ThirdPartyEmoteService()
    private var task: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var migratingSocket: URLSessionWebSocketTask?
    private var migrationReader: Task<Void, Never>?
    private let network = URLSession(configuration: .ephemeral)
    private var lastMessage = Date()
    private var keepalive = 30
    private var lastSent = Date.distantPast
    private var seen: [String] = []
    private var generation = UUID()
    public init() {}
    public func connect(api: TwitchAPIClient, broadcasterID: String, userID: String,
                        providers: Set<EmoteProvider> = Set(EmoteProvider.allCases)) {
        disconnect(); messages = []; seen = []; let current = UUID(); generation = current
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let global = try await api.badges(); let channel = try await api.badges(broadcasterID: broadcasterID)
                guard generation == current else { return }
                for set in global.data + channel.data { for version in set.versions { badgeImages["\(set.setId)/\(version.id)"] = URL(string: version.imageUrl1x) } }
            } catch { self.error = "Chat badges could not be loaded." }
            do {
                let global = try await api.cheermotes(); let channel = try await api.cheermotes(broadcasterID: broadcasterID)
                guard generation == current else { return }
                // Channel cheermotes override global ones with same prefix.
                for entry in global.data + channel.data { cheermotes[entry.prefix.lowercased()] = entry }
            } catch { /* Cheermote images are decorative; text fallback renders. */ }
            // Third-party emotes load independently of badges/EventSub;
            // provider failures degrade to fewer emotes, never broken chat.
            let catalog = await emoteService.catalog(broadcasterID: broadcasterID, providers: providers)
            if generation == current { emoteCatalog = catalog }
            // Twitch native emotes for composer autocomplete/picker.
            // Failure only empties the Twitch section of the picker.
            do {
                let channel = try await api.emotes(broadcasterID: broadcasterID)
                let global = try await api.emotes()
                guard generation == current else { return }
                func options(_ emotes: [Emote], _ scope: String) -> [ChatEmoteOption] {
                    emotes.map { ChatEmoteOption(name: $0.name, imageURL: URL(string: $0.images.url2x),
                                                 providerLabel: "Twitch", scopeLabel: scope) }
                        .sorted { $0.name.lowercased() < $1.name.lowercased() }
                }
                twitchEmoteGroups = [
                    EmoteGroup(providerLabel: "Twitch", scopeLabel: "Channel", options: options(channel.data, "Channel")),
                    EmoteGroup(providerLabel: "Twitch", scopeLabel: "Global", options: options(global.data, "Global")),
                ].filter { !$0.options.isEmpty }
            } catch { /* Picker degrades to third-party/cheermotes. */ }
            var next = URL(string: "wss://eventsub.wss.twitch.tv/ws")!
            var migrated = false; var failures = 0
            while !Task.isCancelled && generation == current {
                let connection = network.webSocketTask(with: next); socket = connection; connection.resume(); lastMessage = .now; status = "Connecting"
                watchdog?.cancel()
                watchdog = Task { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(5)) } catch { return }
                        guard let self, generation == current else { return }
                        if Date().timeIntervalSince(lastMessage) > Double(keepalive + 10) { connection.cancel(with: .goingAway, reason: nil); return }
                    }
                }
                do {
                    while !Task.isCancelled && generation == current {
                        let frame = try await connection.receive(); let data: Data
                        switch frame { case .data(let value): data = value; case .string(let value): data = Data(value.utf8); @unknown default: continue }
                        let envelope = try JSONCoding.decoder().decode(EventSubEnvelope.self, from: data)
                        lastMessage = .now
                        switch envelope.metadata.messageType {
                        case "session_welcome":
                            guard let session = envelope.payload.session else { throw ClientError.invalidResponse }
                            keepalive = session.keepaliveTimeoutSeconds ?? 30
                            if migrated { migratingSocket?.cancel(with: .normalClosure, reason: nil); migratingSocket = nil; migrationReader?.cancel(); migrationReader = nil }
                            if !migrated { try await api.subscribeChat(sessionID: session.id, broadcasterID: broadcasterID, userID: userID) }
                            migrated = false; failures = 0; status = "Connected"; error = nil
                        case "notification":
                            handle(envelope)
                        case "session_reconnect":
                            guard let url = envelope.payload.session?.reconnectUrl else { throw ClientError.invalidResponse }
                            next = try EventSubPolicy.reconnectURL(url); migrated = true
                            migratingSocket = connection
                            migrationReader = Task { [weak self] in
                                do {
                                    while !Task.isCancelled {
                                        let frame = try await connection.receive()
                                        let bytes: Data
                                        switch frame { case .data(let value): bytes = value; case .string(let value): bytes = Data(value.utf8); @unknown default: continue }
                                        let oldEnvelope = try JSONCoding.decoder().decode(EventSubEnvelope.self, from: bytes)
                                        guard let self, generation == current else { return }
                                        handle(oldEnvelope)
                                    }
                                } catch { /* New socket or outer reconnect owns recovery. */ }
                            }
                            // Keep draining old messages until the new welcome transfers subscriptions.
                            break
                        case "revocation": throw ClientError.missingScope
                        default: break
                        }
                        if migrated { break }
                    }
                    if !migrated { connection.cancel(with: .normalClosure, reason: nil) }
                } catch {
                    connection.cancel(with: .goingAway, reason: nil)
                    migratingSocket?.cancel(with: .goingAway, reason: nil); migratingSocket = nil; migrationReader?.cancel(); migrationReader = nil
                    guard !Task.isCancelled, generation == current else { break }
                    self.error = error.localizedDescription
                    if let typed = error as? ClientError, typed == .missingScope || typed == .unauthorized { status = "Reconnect Twitch to authorize chat"; break }
                    status = "Reconnecting"; migrated = false; next = URL(string: "wss://eventsub.wss.twitch.tv/ws")!; failures += 1
                    do { try await Task.sleep(for: .seconds(EventSubPolicy.backoff(attempt: failures))) } catch { break }
                }
            }
            watchdog?.cancel()
        }
    }
    public func send(api: TwitchAPIClient, broadcasterID: String, userID: String, text: String,
                     replyParentMessageID: String? = nil) async -> Bool {
        guard Date().timeIntervalSince(lastSent) >= 1.2 else { error = "Wait a moment before sending another message."; return false }
        lastSent = .now
        do { let response = try await api.sendChat(broadcasterID: broadcasterID, senderID: userID, text: text,
                                                   replyParentMessageID: replyParentMessageID); guard response.isSent else { error = response.dropReason?.message ?? "Twitch did not accept this message."; return false }; error = nil; return true }
        catch { self.error = error.localizedDescription; return false }
    }
    /// Route one notification envelope. Delete/clear handling is fully
    /// implemented here, but those subscription types are deliberately
    /// NOT subscribed (re-checked M3, 2026-12-14): Twitch's EventSub
    /// reference lists moderator authorization for
    /// channel.chat.message_delete / clear / clear_user_messages
    /// (moderator:read:chat_messages family; the chatting user must be
    /// a moderator of the channel), and no source verified that the
    /// existing user:read:chat scope suffices for non-moderators.
    /// Subscribing anyway risks a failed/revoked subscription on the
    /// working message stream, so this stays unsubscribed until a
    /// moderator-scope authorisation flow is deliberately added.
    /// These branches only fire if a future subscription delivers them.
    func handle(_ envelope: EventSubEnvelope) {
        if var event = envelope.payload.event {
            if event.serverTimestamp == nil { event.serverTimestamp = envelope.metadata.timestamp }
            append(event)
        } else if let deletion = envelope.payload.deleteEvent {
            applyDelete(messageId: deletion.messageId)
        } else if let clear = envelope.payload.clearEvent {
            applyClear(targetUserId: clear.targetUserId, targetLogin: clear.targetUserLogin)
        }
    }
    /// Mark one message deleted (kept in place, rendered as deleted,
    /// matching Twitch behaviour rather than silently vanishing).
    func applyDelete(messageId: String) {
        guard let index = messages.firstIndex(where: { $0.messageId == messageId }) else { return }
        messages[index].isDeleted = true
    }
    /// Mark all messages deleted, or only one user's when a target is set.
    func applyClear(targetUserId: String?, targetLogin: String?) {
        for index in messages.indices {
            if let targetUserId, messages[index].chatterUserId != targetUserId { continue }
            if targetUserId == nil, let targetLogin,
               messages[index].chatterUserLogin.lowercased() != targetLogin.lowercased() { continue }
            messages[index].isDeleted = true
        }
    }
    func append(_ event: ChatMessage) {
        guard !seen.contains(event.id) else { return }
        loadCosmeticsIfNeeded(twitchUserID: event.chatterUserId)
        messages.append(event); seen.append(event.id); messages = Array(messages.suffix(300)); seen = Array(seen.suffix(600))
    }
    public func disconnect() { migratingSocket?.cancel(with: .normalClosure, reason: nil); migratingSocket = nil; migrationReader?.cancel(); migrationReader = nil; generation = UUID(); task?.cancel(); task = nil; watchdog?.cancel(); watchdog = nil; socket?.cancel(with: .normalClosure, reason: nil); socket = nil; status = "Disconnected"; badgeImages = [:]; emoteCatalog = EmoteCatalog(); cheermotes = [:]; twitchEmoteGroups = []; cosmetics = [:]; cosmeticsRequested = [] }
}
