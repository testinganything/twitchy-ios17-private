#if os(iOS)
import SwiftUI
import TwitchyChat
import TwitchyAPI
import TwitchyDesignSystem

struct MobileChatView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var companionChat: ChatController? = nil
    var companionBroadcasterID: String? = nil
    var authorizeChat: (() -> Void)? = nil
    private var chat: ChatController { companionChat ?? model.chat }
    @State private var text = ""
    @State private var follow = true
    @State private var sending = false
    @State private var replyTarget: ChatMessage?
    @State private var showingPicker = false
    private var suggestions: [ChatEmoteOption] {
        EmoteAutocomplete.suggestions(for: text, options: chat.composerOptions,
                                      recents: model.personal.data.preferences.recentEmotes)
    }
    private func insert(_ option: ChatEmoteOption) {
        text = EmoteAutocomplete.inserting(option.name, into: text)
        model.personal.data.preferences.recentEmotes = EmoteAutocomplete.recordingUse(
            of: option.name, in: model.personal.data.preferences.recentEmotes)
        composing = true
    }
    @State private var received: [String: Date] = [:]
    @FocusState private var composing: Bool
    private var fixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        MobileFixtures.enabled || ProcessInfo.processInfo.environment["TWITCHY_UI_COMPANION_FIXTURE"] == "live"
        #else
        false
        #endif
    }
    private var messages: [ChatMessage] {
        #if DEBUG && targetEnvironment(simulator)
        if fixture { return MobileFixtures.messages }
        #endif
        let filter = ChatFilter(keywords: model.personal.data.preferences.chatKeywordFilters,
                                ignoredLogins: model.personal.data.preferences.chatIgnoredUsers)
        return filter.isEmpty ? chat.messages : chat.messages.filter { filter.isVisible($0) }
    }
    private var authorized: Bool { fixture || model.auth.session?.scopes.contains("user:read:chat") == true }
    var body: some View {
        if companionChat == nil && model.isOfflinePlayback { OfflineChatNotice() } else {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(messages) { message in
                            ChatMessageView(message: message, receivedAt: received[message.id] ?? .now,
                                            badgeImages: chat.badgeImages, catalog: chat.emoteCatalog,
                                            cheermoteImage: { chat.cheermoteImage(prefix: $0, bits: $1) },
                                            cosmetics: message.chatterUserId.flatMap { chat.cosmetics[$0] ?? nil })
                                .id(message.id).frame(maxWidth: .infinity, alignment: .leading)
                                .contextMenu {
                                    Button { replyTarget = message; composing = true } label: {
                                        Label("Reply", systemImage: "arrowshape.turn.up.left")
                                    }
                                }
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 12)
                }
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { composing = false; model.mobile.isComposing = false })
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .simultaneousGesture(DragGesture().onChanged { _ in follow = false })
                .overlay {
                    if messages.isEmpty {
                        VStack(spacing: 10) {
                            if !authorized {
                                Text("Join the conversation").font(.subheadline.weight(.semibold))
                                Text("Connect your Twitch account with chat permissions.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                Button("Connect chat") { if let authorizeChat { authorizeChat() } else { Task { await model.login(chat: true) } } }.buttonStyle(.bordered).accessibilityIdentifier("chat.authorize")
                            } else {
                                Text(chat.status == "Connected" ? "Be the first to say hello." : "Connecting to live chat…").font(.footnote).foregroundStyle(.secondary)
                            }
                        }.padding(28)
                    }
                }
                .overlay(alignment: .bottom) {
                    if !follow, !messages.isEmpty {
                        Button { follow = true; if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) } } label: {
                            Label("Latest messages", systemImage: "arrow.down").font(.caption.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                        }.background(.regularMaterial, in: Capsule()).padding(.bottom, 10)
                    }
                }
                .onChange(of: messages.last?.id, initial: true) { _, _ in
                    for message in messages where received[message.id] == nil { received[message.id] = .now }
                    let ids = Set(messages.map(\.id)); received = received.filter { ids.contains($0.key) }
                    if follow, model.personal.data.preferences.autoscroll, let last = messages.last {
                        if reduceMotion || model.personal.data.preferences.reduceMotion { proxy.scrollTo(last.id, anchor: .bottom) }
                        else { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
            }
            if let error = chat.error, !fixture { Text(error).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 6) }
            if let replyTarget { ReplyQuoteBar(message: replyTarget) { self.replyTarget = nil } }
            EmoteSuggestionStrip(suggestions: suggestions,
                                 animated: model.personal.data.preferences.animatedEmotes
                                     && !model.personal.data.preferences.reduceMotion,
                                 onSelect: insert)
            Divider()
            HStack(alignment: .bottom, spacing: 10) {
                Button { showingPicker = true } label: {
                    Image(systemName: "face.smiling").font(.system(size: 20))
                        .foregroundStyle(.secondary).frame(width: 36, height: 40)
                }.disabled(!authorized).accessibilityLabel("Emote picker")
                TextField(authorized ? "Send a message" : "Connect to chat", text: $text, axis: .vertical)
                    .lineLimit(1...4).font(.subheadline).padding(.horizontal, 14).padding(.vertical, 11)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 22))
                    .focused($composing).disabled(!authorized).accessibilityIdentifier("chat.input")
                    .submitLabel(.done)
                Button { send() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(TwitchyTheme.accent, in: Circle())
                }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending || chat.status != "Connected" || fixture)
                    .opacity(text.isEmpty ? 0.4 : 1).accessibilityLabel("Send message")
            }.padding(.horizontal, 12).padding(.vertical, 10).background(Color(uiColor: .secondarySystemBackground))
        }
        .background(Color(uiColor: .systemBackground))
        .onChange(of: composing) { _, focused in model.mobile.isComposing = focused }
        .onChange(of: model.mobile.isComposing) { _, focused in if !focused { composing = false } }
        .onDisappear { composing = false; model.mobile.isComposing = false }
        .sheet(isPresented: $showingPicker) {
            EmotePickerSheet(groups: chat.composerGroups,
                             recents: model.personal.data.preferences.recentEmotes,
                             animated: model.personal.data.preferences.animatedEmotes
                                 && !model.personal.data.preferences.reduceMotion,
                             onSelect: insert)
        }
    }
    }
    private func send() {
        guard let api = model.api, let session = model.auth.session, let id = companionBroadcasterID ?? model.mobile.selection?.broadcasterID,
              !fixture, !sending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        sending = true; let message = text; let replyID = replyTarget?.messageId
        Task {
            if await chat.send(api: api, broadcasterID: id, userID: session.userID, text: message,
                               replyParentMessageID: replyID), text == message {
                text = ""; replyTarget = nil
            }
            sending = false
        }
    }
}
#endif
