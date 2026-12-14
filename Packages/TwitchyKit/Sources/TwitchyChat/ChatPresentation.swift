import Foundation

/// Shared chat presentation logic: one tokeniser, colour handling,
/// timestamp formatting and local filters used by every chat renderer
/// (iOS, ChannelDetail, macOS) so platforms cannot drift apart.
/// Pure value logic, no UI imports; renderers map tokens to views.

// MARK: - Tokens

public enum ChatToken: Sendable, Equatable {
    case text(String)
    /// Twitch native emote from a message fragment.
    case twitchEmote(id: String, name: String)
    /// 7TV/BTTV/FFZ emote matched by word in a text fragment.
    case thirdPartyEmote(ThirdPartyEmote)
    /// Cheermote fragment: rendered as text + amount until Helix
    /// bits/cheermotes images are wired up (see matrix).
    case cheer(prefix: String, bits: Int, tier: Int)
    case mention(login: String, name: String)
}

public enum ChatTokeniser {
    /// The single tokenisation path. Fragment order is preserved; Twitch
    /// emote/cheer/mention fragments stay atomic, text fragments are
    /// word-split for third-party emotes. With emotes disabled everything
    /// degrades to plain text (previous behaviour).
    public static func tokens(for message: ChatMessage, catalog: EmoteCatalog, emotesEnabled: Bool) -> [ChatToken] {
        guard emotesEnabled, !message.message.fragments.isEmpty else {
            return message.message.text.isEmpty ? [] : [.text(message.message.text)]
        }
        var tokens: [ChatToken] = []
        for fragment in message.message.fragments {
            if let emote = fragment.emote {
                tokens.append(.twitchEmote(id: emote.id, name: fragment.text))
            } else if let cheer = fragment.cheermote {
                tokens.append(.cheer(prefix: cheer.prefix, bits: cheer.bits, tier: cheer.tier))
            } else if let mention = fragment.mention {
                tokens.append(.mention(login: mention.userLogin, name: mention.userName))
            } else if catalog.count > 0 {
                for token in catalog.tokenise(fragment.text) {
                    switch token {
                    case .text(let value): if !value.isEmpty { tokens.append(.text(value)) }
                    case .emote(let emote): tokens.append(.thirdPartyEmote(emote))
                    }
                }
            } else if !fragment.text.isEmpty {
                tokens.append(.text(fragment.text))
            }
        }
        return tokens
    }
}

// MARK: - Username colour

/// sRGB components 0...1, UI-framework independent.
public struct ChatRGB: Sendable, Equatable {
    public var red: Double; public var green: Double; public var blue: Double
    public init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }
    public var hexValue: UInt32 {
        UInt32((red * 255).rounded()) << 16 | UInt32((green * 255).rounded()) << 8 | UInt32((blue * 255).rounded())
    }
    /// WCAG relative luminance.
    public var luminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

public enum ChatColour {
    /// Twitch's default name colours, used deterministically by login hash
    /// when the chatter has no colour set (empty/invalid server value).
    static let fallbackPalette: [UInt32] = [
        0xFF0000, 0x0000FF, 0x00FF00, 0xB22222, 0xFF7F50, 0x9ACD32, 0xFF4500,
        0x2E8B57, 0xDAA520, 0xD2691E, 0x5F9EA0, 0x1E90FF, 0xFF69B4, 0x8A2BE2, 0x00FF7F,
    ]

    public static func parse(_ value: String) -> ChatRGB? {
        let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
        guard hex.count == 6, let raw = UInt32(hex, radix: 16) else { return nil }
        return ChatRGB(red: Double(raw >> 16 & 0xFF) / 255,
                       green: Double(raw >> 8 & 0xFF) / 255,
                       blue: Double(raw & 0xFF) / 255)
    }

    /// Stable per-login fallback (FNV-1a; not Swift's seeded hash, which
    /// changes between launches).
    public static func fallback(login: String) -> ChatRGB {
        var hash: UInt32 = 0x811C_9DC5
        for byte in login.lowercased().utf8 { hash = (hash ^ UInt32(byte)) &* 0x0100_0193 }
        let raw = fallbackPalette[Int(hash % UInt32(fallbackPalette.count))]
        return parse(String(format: "%06X", raw))!
    }

    /// Username colour for a message: server colour if valid, else the
    /// deterministic fallback, then contrast-clamped against the chat
    /// background so near-black names stay readable on dark themes and
    /// near-white names on light themes. Clamping moves luminance into
    /// range by blending toward white/black, preserving hue direction.
    public static func usernameColour(serverColour: String, login: String, darkBackground: Bool) -> ChatRGB {
        let base = parse(serverColour) ?? fallback(login: login)
        return clamped(base, darkBackground: darkBackground)
    }

    static func clamped(_ colour: ChatRGB, darkBackground: Bool) -> ChatRGB {
        // Contrast ratio targets vs pure black/white backgrounds:
        // dark UI needs luminance >= ~0.18, light UI <= ~0.35.
        var result = colour
        if darkBackground {
            var steps = 0
            while result.luminance < 0.18, steps < 20 {
                result = blend(result, toward: ChatRGB(red: 1, green: 1, blue: 1), fraction: 0.12)
                steps += 1
            }
        } else {
            var steps = 0
            while result.luminance > 0.35, steps < 20 {
                result = blend(result, toward: ChatRGB(red: 0, green: 0, blue: 0), fraction: 0.12)
                steps += 1
            }
        }
        return result
    }

    private static func blend(_ colour: ChatRGB, toward target: ChatRGB, fraction: Double) -> ChatRGB {
        ChatRGB(red: colour.red + (target.red - colour.red) * fraction,
                green: colour.green + (target.green - colour.green) * fraction,
                blue: colour.blue + (target.blue - colour.blue) * fraction)
    }
}

// MARK: - Timestamps

public enum ChatTimestampFormat: String, Sendable, CaseIterable {
    case short          // 20:31
    case withSeconds    // 20:31:05
}

public enum ChatTimestamp {
    /// Parse EventSub `message_timestamp` (RFC 3339; fractional seconds
    /// may or may not be present).
    public static func parse(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: value)
    }

    public static func format(_ date: Date, style: ChatTimestampFormat,
                              timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = style == .withSeconds ? .medium : .short
        return formatter.string(from: date)
    }
}

// MARK: - Local filters & mentions

/// Client-side chat filtering. Empty lists = everything visible, which is
/// the default and preserves previous behaviour exactly.
public struct ChatFilter: Sendable, Equatable {
    public var keywords: [String]
    public var ignoredLogins: [String]
    public init(keywords: [String] = [], ignoredLogins: [String] = []) {
        self.keywords = keywords
        self.ignoredLogins = ignoredLogins
    }
    public var isEmpty: Bool {
        keywords.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } && ignoredLogins.isEmpty
    }
    public func isVisible(_ message: ChatMessage) -> Bool {
        if ignoredLogins.contains(where: { $0.lowercased() == message.chatterUserLogin.lowercased() }) {
            return false
        }
        let text = message.message.text.lowercased()
        for keyword in keywords {
            let needle = keyword.trimmingCharacters(in: .whitespaces).lowercased()
            if !needle.isEmpty, text.contains(needle) { return false }
        }
        return true
    }
}

public enum ChatMention {
    /// True when the message mentions `ownLogin` (fragment mention or a
    /// whole-word @login in text). Own messages never count.
    public static func mentionsOwnLogin(_ message: ChatMessage, ownLogin: String?) -> Bool {
        guard let ownLogin, !ownLogin.isEmpty else { return false }
        let own = ownLogin.lowercased()
        guard message.chatterUserLogin.lowercased() != own else { return false }
        for fragment in message.message.fragments {
            if fragment.mention?.userLogin.lowercased() == own { return true }
        }
        let words = message.message.text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" && $0 != "@" })
        return words.contains { $0 == "@\(own)" }
    }
}
