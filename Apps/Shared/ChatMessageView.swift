import SwiftUI
import TwitchyChat
import TwitchyCore
import TwitchyDesignSystem

/// The one chat message renderer for iOS, iPad and macOS (M2 unification).
/// Tokenisation, colour, timestamp and mention logic live in TwitchyChat
/// (`ChatTokeniser`, `ChatColour`, `ChatTimestamp`, `ChatMention`); this
/// view only maps tokens to SwiftUI. Platform differences are limited to
/// sizes passed in by callers.
struct ChatMessageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// M7: chat font preference scales with Dynamic Type instead of
    /// pinning a fixed point size.
    private var scaledChatFontSize: CGFloat {
        let base = preferences.chatFontSize
        let factor: Double = switch dynamicTypeSize {
        case .xSmall: 0.85
        case .small: 0.92
        case .medium: 0.96
        case .large: 1.0
        case .xLarge: 1.08
        case .xxLarge: 1.16
        case .xxxLarge: 1.25
        default: 1.4
        }
        return CGFloat(base * factor)
    }
    let message: ChatMessage
    /// Local receipt time, used only when the server timestamp is absent.
    var receivedAt: Date = .now
    var badgeImages: [String: URL] = [:]
    var catalog = EmoteCatalog()
    var cheermoteImage: (String, Int) -> URL? = { _, _ in nil }
    /// 7TV cosmetics for this chatter, when loaded (M3).
    var cosmetics: SevenTVCosmetics? = nil
    /// Size overrides; nil uses the chat size preferences (M3).
    var emoteSize: CGFloat? = nil
    var badgeSize: CGFloat? = nil
    private var effectiveEmoteSize: CGFloat { emoteSize ?? CGFloat(preferences.chatEmoteSize) }
    private var effectiveBadgeSize: CGFloat { badgeSize ?? CGFloat(preferences.chatBadgeSize) }
    private var animateEmotes: Bool {
        preferences.animatedEmotes && !preferences.reduceMotion && !systemReduceMotion
    }
    /// Catalog with provider toggles applied at render time, so
    /// changing a toggle takes effect without reconnecting chat.
    private var visibleCatalog: EmoteCatalog {
        var providers: Set<EmoteProvider> = []
        if preferences.sevenTVEmotes { providers.insert(.sevenTV) }
        if preferences.betterTTVEmotes { providers.insert(.betterTTV) }
        if preferences.frankerFaceZEmotes { providers.insert(.frankerFaceZ) }
        return catalog.filtering(providers: providers)
    }

    private var preferences: Preferences { model.personal.data.preferences }
    private var mentioned: Bool {
        preferences.chatMentionHighlight
            && ChatMention.mentionsOwnLogin(message, ownLogin: model.auth.session?.login)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let reply = message.reply {
                Text("Replying to @\(reply.parentUserLogin): \(reply.parentMessageBody)")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            ChatFlowLayout(spacing: 2) {
                if preferences.timestamps {
                    Text(ChatTimestamp.format(message.serverTimestamp ?? receivedAt,
                                              style: ChatTimestampFormat(rawValue: preferences.chatTimestampFormat) ?? .short))
                        .font(.caption2).foregroundStyle(.tertiary).padding(.trailing, 3)
                }
                ForEach(message.badges, id: \.setId) { badge in
                    if let url = badgeImages["\(badge.setId)/\(badge.id)"] {
                        AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { Color.clear }
                            .frame(width: effectiveBadgeSize, height: effectiveBadgeSize).accessibilityLabel(badge.setId)
                    }
                }
                if let cosmetics, let badgeURL = cosmetics.badgeImageURL {
                    AnimatedEmoteImage(url: badgeURL, name: cosmetics.badgeName ?? "7TV badge",
                                       size: effectiveBadgeSize, animated: animateEmotes)
                }
                usernameText.padding(.trailing, 2)
                if message.deleted {
                    Text("<message deleted>").italic().foregroundStyle(.secondary)
                } else {
                    tokenViews
                }
            }
        }
        .font(.system(size: scaledChatFontSize))
        .padding(.horizontal, mentioned || message.isHighlighted ? 6 : 0)
        .padding(.vertical, mentioned || message.isHighlighted ? 3 : 0)
        .background(mentioned ? TwitchyTheme.accent.opacity(0.18)
                    : message.isHighlighted ? TwitchyTheme.highlight.opacity(0.18) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message.chatterUserName + ": "
                            + (message.deleted ? "message deleted" : message.message.text))
    }

    @ViewBuilder private var tokenViews: some View {
        ForEach(Array(ChatTokeniser.tokens(for: message, catalog: visibleCatalog,
                                           emotesEnabled: preferences.emotes).enumerated()),
                id: \.offset) { _, token in
            switch token {
            case .text(let value):
                ForEach(Array(value.split(separator: " ", omittingEmptySubsequences: false).enumerated()),
                        id: \.offset) { _, word in Text(String(word) + " ") }
            case .twitchEmote(let id, let name):
                AnimatedEmoteImage(
                    url: URL(string: "https://static-cdn.jtvnw.net/emoticons/v2/\(id)/default/dark/2.0"),
                    name: name, size: effectiveEmoteSize, animated: animateEmotes)
            case .thirdPartyEmote(let emote):
                if let url = emote.url(preferredScale: 2) {
                    AnimatedEmoteImage(url: url, name: emote.name, size: effectiveEmoteSize,
                                       animated: animateEmotes && emote.animated)
                } else { Text(emote.name + " ") }
            case .cheer(let prefix, let bits, _):
                if let url = cheermoteImage(prefix, bits) {
                    AnimatedEmoteImage(url: url, name: "\(prefix)\(bits)",
                                       size: effectiveEmoteSize, animated: animateEmotes)
                        .accessibilityLabel("Cheered \(bits) bits")
                    Text("\(bits) ").fontWeight(.semibold).foregroundStyle(TwitchyTheme.highlight)
                } else {
                    Text("\(prefix)\(bits) ").fontWeight(.semibold).foregroundStyle(TwitchyTheme.highlight)
                        .accessibilityLabel("Cheered \(bits) bits")
                }
            case .mention(_, let name):
                Text("@\(name) ").fontWeight(.semibold)
            }
        }
    }

    /// Username with 7TV paint when available: gradient stops render
    /// as a linear gradient, a lone style colour renders solid,
    /// otherwise the Twitch/fallback colour. Paint is decorative;
    /// any missing data degrades to the plain colour.
    @ViewBuilder private var usernameText: some View {
        if let cosmetics, cosmetics.paintStops.count >= 2 {
            Text(message.chatterUserName + ":").fontWeight(.semibold)
                .foregroundStyle(LinearGradient(
                    stops: cosmetics.paintStops.map {
                        Gradient.Stop(color: Color(red: $0.red, green: $0.green, blue: $0.blue),
                                      location: CGFloat(min(1, max(0, $0.position))))
                    }, startPoint: .leading, endPoint: .trailing))
        } else if let cosmetics, let rgba = cosmetics.styleColorRGBA {
            Text(message.chatterUserName + ":").fontWeight(.semibold)
                .foregroundStyle(Color(red: Double((rgba >> 24) & 0xFF) / 255,
                                       green: Double((rgba >> 16) & 0xFF) / 255,
                                       blue: Double((rgba >> 8) & 0xFF) / 255))
        } else {
            Text(message.chatterUserName + ":").fontWeight(.semibold)
                .foregroundStyle(usernameColor)
        }
    }

    private var usernameColor: Color {
        let rgb = ChatColour.usernameColour(serverColour: message.color,
                                            login: message.chatterUserLogin,
                                            darkBackground: colorScheme == .dark)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

/// Inline badges, names, words and emotes wrap together.
struct ChatFlowLayout: Layout {
    let spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: positions(width: width, subviews: subviews).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(width: bounds.width, subviews: subviews)
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + layout.points[index].x,
                                   y: bounds.minY + layout.points[index].y),
                       anchor: .topLeading,
                       proposal: ProposedViewSize(width: min(bounds.width, view.sizeThatFits(.unspecified).width),
                                                  height: nil))
        }
    }
    private func positions(width: CGFloat, subviews: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(
                width: min(width, view.sizeThatFits(.unspecified).width), height: nil))
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (points, y + rowHeight)
    }
}
