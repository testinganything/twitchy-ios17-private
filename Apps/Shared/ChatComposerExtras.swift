import SwiftUI
import TwitchyChat
import TwitchyCore

/// Composer additions shared by the iOS and ChannelDetail/macOS chat
/// surfaces (M3): emote suggestion strip, emote picker sheet and the
/// reply quote bar. Logic lives in TwitchyChat.EmoteAutocomplete;
/// these views only render and report selection.

struct EmoteSuggestionStrip: View {
    let suggestions: [ChatEmoteOption]
    var animated: Bool = true
    let onSelect: (ChatEmoteOption) -> Void
    var body: some View {
        if !suggestions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(suggestions) { option in
                        Button { onSelect(option) } label: {
                            HStack(spacing: 5) {
                                AnimatedEmoteImage(url: option.imageURL, name: option.name,
                                                   size: 22, animated: animated)
                                Text(option.name).font(.caption).lineLimit(1)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Insert emote \(option.name)")
                    }
                }.padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
    }
}

struct ReplyQuoteBar: View {
    let message: ChatMessage
    let onCancel: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left.fill").font(.caption)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Replying to \(message.chatterUserName)")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                Text(message.message.text).font(.caption)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { onCancel() } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }.buttonStyle(.plain).accessibilityLabel("Cancel reply")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color.primary.opacity(0.06))
    }
}

/// Emote picker: Recent first, then provider/scope groups
/// (Twitch channel/global, 7TV/BTTV/FFZ channel/global as loaded),
/// with substring search. Tap inserts and dismisses.
struct EmotePickerSheet: View {
    let groups: [EmoteGroup]
    let recents: [String]
    var animated: Bool = true
    let onSelect: (ChatEmoteOption) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var recentOptions: [ChatEmoteOption] {
        let byName = Dictionary(groups.flatMap(\.options).map { ($0.name, $0) },
                                uniquingKeysWith: { first, _ in first })
        return EmoteAutocomplete.filtered(recents.compactMap { byName[$0] }, query: query)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if !recentOptions.isEmpty {
                        section(title: "Recent", options: recentOptions)
                    }
                    ForEach(groups) { group in
                        let options = EmoteAutocomplete.filtered(group.options, query: query)
                        if !options.isEmpty { section(title: group.title, options: options) }
                    }
                    if groups.allSatisfy({ EmoteAutocomplete.filtered($0.options, query: query).isEmpty }),
                       recentOptions.isEmpty {
                        Text(groups.isEmpty
                             ? "No emotes loaded yet. They appear once chat connects."
                             : "No emotes match “\(query)”.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }.padding(16)
            }
            .navigationTitle("Emotes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $query, prompt: "Search emotes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func section(title: String, options: [ChatEmoteOption]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                ForEach(options) { option in
                    Button {
                        onSelect(option); dismiss()
                    } label: {
                        VStack(spacing: 4) {
                            AnimatedEmoteImage(url: option.imageURL, name: option.name,
                                               size: 32, animated: animated)
                            Text(option.name).font(.caption2).lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Insert emote \(option.name)")
                }
            }
        }
    }
}


extension Preferences {
    /// Enabled third-party emote providers from settings toggles (M3).
    var enabledEmoteProviders: Set<EmoteProvider> {
        var providers: Set<EmoteProvider> = []
        if sevenTVEmotes { providers.insert(.sevenTV) }
        if betterTTVEmotes { providers.insert(.betterTTV) }
        if frankerFaceZEmotes { providers.insert(.frankerFaceZ) }
        return providers
    }
}
