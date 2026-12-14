import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif
import TwitchyCore
import TwitchyPlayback
import TwitchyAPI
import TwitchySources
import TwitchyDesignSystem

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 20) { DiscoveryImage(model.user.flatMap { URL(string: $0.profileImageUrl) }, symbol: "person.crop.circle").frame(width: 90, height: 90).clipShape(Circle()); VStack(alignment: .leading) { Text(model.user?.displayName ?? model.auth.session?.login ?? "Your Twitch account").font(.title.bold()); Text(model.user.map { "@\($0.login)" } ?? model.auth.session.map { "@\($0.login)" } ?? "Connect your Twitch account").foregroundStyle(.secondary); Text(model.accountStatus).font(.caption).foregroundStyle(TwitchyTheme.live) } }
                if let error = model.auth.error, !model.isOffline { Notice(error) }
                if !model.accountSignedIn { Button(model.twitchConnectTitle) { Task { await model.login() } }.buttonStyle(.borderedProminent).disabled(model.auth.isSigningIn) }
                else { Button("Sign out") { Task { model.chat.disconnect(); await model.auth.logout(); await model.playback.stop(); await model.refresh() } } }
                Button { model.showingSettings = true } label: { Label("Settings", systemImage: "gearshape").font(.headline) }.accessibilityIdentifier("profile.settings")
                Divider()
                #if os(tvOS)
                Text("Watch history").font(.title2.bold())
                ForEach(model.personal.data.history) { entry in Button { model.open(login: entry.login, name: entry.title) } label: { HStack { Text(entry.title); Spacer(); Text(entry.watchedAt, style: .date).font(.caption).foregroundStyle(.secondary) } } }
                #else
                WatchHistoryRow()
                #endif
                if !model.personal.data.history.isEmpty { Button("Clear watch history", role: .destructive) { model.personal.clearHistory() } }
                if let error = model.personal.error { Notice(error) }
                Divider(); Text("Twitchy · 0.1.0").font(.headline); Text("Your streams. Your way.").foregroundStyle(.secondary); Text("An independent third-party client by Rafael Reverberi. Not affiliated with Twitch.").font(.caption).foregroundStyle(.secondary)
            }.padding(28)
        }
    }
}
#if !os(tvOS)
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var settingsQuery = ""
    #if os(macOS)
    @AppStorage(DiscordPresence.enabledKey) private var discordEnabled = false
    @AppStorage(DiscordPresence.applicationIDKey) private var discordApplicationID = ""
    #endif
    var body: some View {
        @Bindable var model = model
        @Bindable var personal = model.personal
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                if !settingsQuery.isEmpty {
                    Section("Matching settings") {
                        let matches = SettingsRegistry.search(settingsQuery)
                        if matches.isEmpty { Text("No settings match “\(settingsQuery)”.").foregroundStyle(.secondary) }
                        ForEach(matches) { descriptor in
                            Button {
                                withAnimation(model.personal.data.preferences.reduceMotion ? nil : .easeInOut) {
                                    proxy.scrollTo(descriptor.id, anchor: .top)
                                }
                            } label: {
                                HStack { Text(descriptor.title); Spacer(); Text(descriptor.section).font(.caption).foregroundStyle(.secondary) }
                            }
                            .accessibilityLabel("\(descriptor.title), in \(descriptor.section)")
                        }
                    }
                }
                Section("Twitch account") {
                    Color.clear.frame(height: 0).id("account").accessibilityHidden(true)
                    Text(model.auth.session.map { "Signed in as @\($0.login)" } ?? "Connect your Twitch account").font(.headline)
                    Text(model.accountStatus).foregroundStyle(.secondary)
                    if model.auth.deviceCode == nil {
                        if !model.accountSignedIn {
                            if model.hasTwitchRegistration {
                                Button("Sign in with Twitch") { Task { await model.login() } }
                                    .disabled(model.auth.isSigningIn).accessibilityIdentifier("oauth.signIn")
                            } else {
                                NavigationLink("Set Up Twitch Connection") { TwitchRegistrationTutorial() }
                                    .accessibilityIdentifier("oauth.setup")
                            }
                        }
                        if !model.isOffline, model.auth.status == "Connected", model.auth.session?.scopes.contains("user:read:chat") == false {
                            Button("Enable Twitch chat") { Task { await model.login(chat: true) } }
                        }
                    }
                    if let code = model.auth.deviceCode {
                        Text("Confirm access in your browser. Twitchy will finish signing in automatically.")
                        if let url = URL(string: code.verificationUri), url.scheme == "https", url.host == "www.twitch.tv" || url.host == "twitch.tv" { Link("Continue on Twitch", destination: url) }
                        Text("If asked, enter this code:").font(.caption)
                        Text(code.userCode).font(.title.monospaced().bold())
                        ProgressView("Waiting for Twitch")
                        Button("Cancel sign-in") { model.auth.cancelLogin() }
                    }
                    Text("Your sign-in is stored securely on this device and renewed automatically.").font(.caption).foregroundStyle(.secondary)
                    if model.auth.session != nil { Button("Sign out", role: .destructive) { Task { model.chat.disconnect(); await model.auth.logout(); await model.refresh() } } }
                    if let error = model.auth.error, !model.isOffline { Notice(error) }
                }
                Section("Sources") {
                    Color.clear.frame(height: 0).id("sources").accessibilityHidden(true)
                    NavigationLink { SourcesView() } label: { Label("Streaming sources", systemImage: "server.rack") }; Text(model.sources.active?.name ?? "No streaming source selected").foregroundStyle(.secondary) }
                Section("iCloud Sync") {
                    Color.clear.frame(height: 0).id("icloud").accessibilityHidden(true)
                    Label(model.sync.cloud.status, systemImage: "icloud")
                    if let date = model.sync.cloud.lastSyncedAt { Text("Last synced \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
                    Button("Sync now") { Task { await model.sync.sync() } }.disabled(model.sync.cloud.isSyncing)
                    Text("Sources and their access tokens, your Twitch Client ID, preferences, searches and watch history sync through your iCloud account. Sign in to Twitch separately on each device. Downloaded files stay on this device.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Playback") {
                    Color.clear.frame(height: 0).id("quality").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("autoplay").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("pip").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("retry").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("speed").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("backgroundAudio").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("chatOverlay").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("chatPosition").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("controlsAutoHide").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("videoFill").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("playerButtons").accessibilityHidden(true)
                    Picker("Preferred quality", selection: $personal.data.preferences.preferredQuality) {
                        Text("Best").tag("auto")
                        ForEach(model.playback.qualities.filter { $0 != "auto" }, id: \.self) { Text($0).tag($0) }
                    }
                    Text("Best lets your source select the highest available quality. Additional qualities appear after a stream starts.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Autoplay when opening a channel", isOn: $personal.data.preferences.autoplay)
                    Toggle("Picture in Picture", isOn: $personal.data.preferences.pictureInPicture)
                    Toggle("Retry playback after an interruption", isOn: $personal.data.preferences.retryPlayback)
                    Picker("Playback speed", selection: $personal.data.preferences.playbackSpeed) {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { speed in
                            Text(speed == 1 ? "1×" : String(format: "%g×", speed)).tag(speed)
                        }
                    }
                    Toggle("Background audio", isOn: $personal.data.preferences.backgroundAudio)
                    Text("Keep audio playing when the app is backgrounded and Picture in Picture is unavailable. Turning this off pauses playback shortly after backgrounding.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Chat overlay in fullscreen", isOn: $personal.data.preferences.chatOverlay)
                    Picker("Chat position", selection: $personal.data.preferences.chatPosition) {
                        ForEach(ChatPosition.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                    Text("Right-side chat applies on wide screens (landscape or iPad); portrait always shows chat below the video.")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("Hide player controls after", selection: $personal.data.preferences.controlsAutoHideSeconds) {
                        Text("Never").tag(0.0)
                        ForEach([2.0, 4.0, 6.0, 10.0], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                    }
                    Toggle("Fill video (crop to screen)", isOn: $personal.data.preferences.videoFill)
                    NavigationLink("Player buttons") {
                        List {
                            ForEach(["speed", "sleepTimer", "audioOnly", "pictureInPicture", "quality", "aspect", "chatOverlay", "diagnostics"], id: \.self) { raw in
                                Toggle(["speed": "Playback speed", "sleepTimer": "Sleep timer", "audioOnly": "Audio only", "pictureInPicture": "Picture in Picture", "quality": "Quality", "aspect": "Fill / fit", "chatOverlay": "Chat overlay", "diagnostics": "Diagnostics"][raw] ?? raw, isOn: Binding(
                                    get: { !personal.data.preferences.hiddenPlayerButtons.contains(raw) },
                                    set: { shown in
                                        personal.data.preferences.hiddenPlayerButtons = shown
                                            ? personal.data.preferences.hiddenPlayerButtons.filter { $0 != raw }
                                            : personal.data.preferences.hiddenPlayerButtons + [raw]
                                    }))
                            }
                        }.navigationTitle("Player buttons")
                    }
                }
                #if os(macOS)
                Section("Discord") {
                    Toggle("Discord Rich Presence", isOn: $discordEnabled)
                    if discordEnabled {
                        if DiscordPresence.defaultApplicationID.isEmpty {
                            TextField("Discord Application ID", text: $discordApplicationID)
                            Link("Discord Developer Portal", destination: URL(string: "https://discord.com/developers/applications")!)
                        }
                        Text("Shares the channel you’re watching and your viewing time through the Discord desktop app. Activity sharing must be enabled in Discord.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                #endif
                Section("Downloads") {
                    Color.clear.frame(height: 0).id("downloads").accessibilityHidden(true)
                    Stepper("Simultaneous downloads: \(personal.data.preferences.maxConcurrentDownloads)",
                            value: $personal.data.preferences.maxConcurrentDownloads, in: 1...5)
                    Toggle("Wi-Fi only downloads", isOn: $personal.data.preferences.downloadsWiFiOnly)
                    Stepper(personal.data.preferences.downloadStorageLimitGB == 0
                                ? "Storage limit: none"
                                : "Storage limit: \(Int(personal.data.preferences.downloadStorageLimitGB)) GB",
                            value: $personal.data.preferences.downloadStorageLimitGB, in: 0...100, step: 1)
                    Text("Downloads require a Twitchy Server source. Paused downloads keep resume data; transfers use a background session.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Chat") {
                    Color.clear.frame(height: 0).id("chat").accessibilityHidden(true)
                    Toggle("Show chat", isOn: $personal.data.preferences.showChat)
                    #if os(tvOS)
                    Picker("Chat font size", selection: $personal.data.preferences.chatFontSize) { ForEach([14.0, 18.0, 22.0, 26.0], id: \.self) { Text(String(Int($0))).tag($0) } }
                    #else
                    Stepper("Font size: \(Int(personal.data.preferences.chatFontSize))", value: $personal.data.preferences.chatFontSize, in: 12...28)
                    #endif
                    Toggle("Show timestamps", isOn: $personal.data.preferences.timestamps)
                    if personal.data.preferences.timestamps {
                        Picker("Timestamp format", selection: $personal.data.preferences.chatTimestampFormat) {
                            Text("Hour and minute").tag("short")
                            Text("With seconds").tag("withSeconds")
                        }
                    }
                    Toggle("Show emotes", isOn: $personal.data.preferences.emotes)
                    if personal.data.preferences.emotes {
                        Toggle("7TV emotes", isOn: $personal.data.preferences.sevenTVEmotes)
                        Toggle("BetterTTV emotes", isOn: $personal.data.preferences.betterTTVEmotes)
                        Toggle("FrankerFaceZ emotes", isOn: $personal.data.preferences.frankerFaceZEmotes)
                        Toggle("Animate animated emotes", isOn: $personal.data.preferences.animatedEmotes)
                        Stepper("Emote size: \(Int(personal.data.preferences.chatEmoteSize))",
                                value: $personal.data.preferences.chatEmoteSize, in: 14...48, step: 2)
                        Stepper("Badge size: \(Int(personal.data.preferences.chatBadgeSize))",
                                value: $personal.data.preferences.chatBadgeSize, in: 10...32, step: 1)
                    }
                    Toggle("Highlight mentions of me", isOn: $personal.data.preferences.chatMentionHighlight)
                    Toggle("Automatically scroll to latest", isOn: $personal.data.preferences.autoscroll)
                    TextField("Hide messages containing (comma separated)", text: Binding(
                        get: { personal.data.preferences.chatKeywordFilters.joined(separator: ", ") },
                        set: { personal.data.preferences.chatKeywordFilters = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                    TextField("Ignored users (comma separated logins)", text: Binding(
                        get: { personal.data.preferences.chatIgnoredUsers.joined(separator: ", ") },
                        set: { personal.data.preferences.chatIgnoredUsers = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty } }))
                }
                Section("Downloads") { Text("Stored: \(ByteCountFormatter.string(fromByteCount: model.downloads.storageBytes, countStyle: .file))"); Text("Authorized media only. Transfers stay local. Apple TV does not store offline downloads.").font(.caption).foregroundStyle(.secondary) }
                Section("Appearance") {
                    Color.clear.frame(height: 0).id("appearance").accessibilityHidden(true)
                    Picker("Theme", selection: Binding(
                        get: { personal.data.preferences.appearanceMode },
                        set: { raw in
                            personal.data.preferences.appearanceMode = raw
                            personal.data.preferences.darkTheme = (raw == AppearanceMode.dark.rawValue)
                        })) {
                        ForEach(AppearanceMode.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                    Picker("Accent colour", selection: $personal.data.preferences.accentChoice) {
                        ForEach(AccentChoice.allCases, id: \.rawValue) { choice in
                            Label(choice.label, systemImage: "circle.fill")
                                .foregroundStyle(TwitchyTheme.accentColor(choice)).tag(choice.rawValue)
                        }
                    }
                    Picker("List density", selection: $personal.data.preferences.listDensity) {
                        ForEach(ListDensity.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                    Picker("Thumbnail size", selection: $personal.data.preferences.thumbnailSize) {
                        ForEach(ThumbnailSize.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                    Toggle("Reduce animations", isOn: $personal.data.preferences.reduceMotion)
                    Text("Reduce animations also follows the system Reduce Motion setting for animated emotes and transitions.")
                        .font(.caption).foregroundStyle(.secondary)
                    NavigationLink("Home sections") { HomeSectionsSettingsView() }
                        .id("homeSections")
                }
                Section("Browsing") {
                    Color.clear.frame(height: 0).id("browsing").accessibilityHidden(true)
                    Picker("Stream language", selection: $personal.data.preferences.streamLanguage) {
                        Text("Any language").tag("")
                        ForEach(StreamLanguages.common, id: \.code) { language in
                            Text(language.name).tag(language.code)
                        }
                    }
                    Picker("Sort streams", selection: $personal.data.preferences.streamSort) {
                        ForEach(StreamSort.allCases, id: \.rawValue) { sort in Text(sort.label).tag(sort.rawValue) }
                    }
                    Picker("Sort followed channels", selection: $personal.data.preferences.channelSort) {
                        ForEach(ChannelSort.allCases, id: \.rawValue) { sort in Text(sort.label).tag(sort.rawValue) }
                    }
                    Picker("Sort categories", selection: $personal.data.preferences.categorySort) {
                        ForEach(CategorySort.allCases, id: \.rawValue) { sort in Text(sort.label).tag(sort.rawValue) }
                    }
                    Toggle("Save recent searches", isOn: $personal.data.preferences.recentSearchesEnabled)
                    if !personal.data.recentSearches.isEmpty {
                        Button("Clear recent searches", role: .destructive) { personal.clearRecentSearches() }
                    }
                    ForEach(personal.data.savedFilters ?? []) { filter in
                        HStack {
                            Text(filter.name)
                            Spacer()
                            Button("Delete", role: .destructive) { personal.deleteFilter(id: filter.id) }
                        }
                    }
                    #if os(iOS)
                    Toggle("Live notifications (best effort)", isOn: Binding(
                        get: { personal.data.preferences.liveNotifications },
                        set: { enabled in
                            personal.data.preferences.liveNotifications = enabled
                            Task { await LiveNotifications.setEnabled(enabled, model: model) }
                        }))
                    Text("Checks followed channels during iOS background refresh and posts a local notification when one goes live. iOS decides when (or whether) background refresh runs, so alerts can be delayed or missed. This is not push notification and needs no server.")
                        .font(.caption).foregroundStyle(.secondary)
                    #endif
                }
                Section("Data") {
                    Color.clear.frame(height: 0).id("backup").accessibilityHidden(true)
                    Color.clear.frame(height: 0).id("diagnostics").accessibilityHidden(true)
                    NavigationLink("Backup & restore") { BackupSettingsView() }
                    NavigationLink("Diagnostics") { DiagnosticsSettingsView() }
                    Text("Backups contain preferences and personal data only — never sign-in tokens, source credentials, or your Twitch Client ID.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Color.clear.frame(height: 0).id("advanced").accessibilityHidden(true)
                    NavigationLink { AdvancedSettingsView() } label: { Label("Advanced", systemImage: "gearshape.2") }
                        .accessibilityIdentifier("settings.advanced")
                }
                Section("About") {
                    Color.clear.frame(height: 0).id("about").accessibilityHidden(true)
                    Text("Twitchy 0.1.0 (1) · Rafael Reverberi")
                    NavigationLink("Privacy") { LegalView(title: "Privacy", text: "Twitch authentication and metadata go directly to Twitch. Your configured streaming source receives playback and authorized download requests, plus its own credentials. Twitch credentials are never sent to it. Twitch sign-in stays in device-only Keychain entries. With a provisioned iCloud build, sources including their access tokens, preferences, public app settings, recent searches and watch history sync through encrypted private CloudKit records. The offline sync journal is encrypted; imported source tokens enter the source Keychain. Downloads stay local. Viewing time is used locally to rank live channels. No analytics is collected. Chat history is held only in bounded memory.") }
                    NavigationLink("License & acknowledgments") { LegalView(title: "License", text: "Original Twitchy code is licensed under the MIT License. Copyright © 2026 Rafael Reverberi. Permission is granted to use, copy, modify, merge, publish, distribute, sublicense and sell copies subject to preserving the copyright and license notice. Software is provided AS IS without warranty. Uses Apple system frameworks; no third-party runtime packages. Twitchy is not affiliated with or endorsed by Twitch.") }
                    Link("Twitch Developer documentation", destination: URL(string: "https://dev.twitch.tv/docs/")!)
                }
            }
            #if !os(tvOS)
            .formStyle(.grouped)
            #endif
            .searchable(text: $settingsQuery, prompt: "Search settings")
            .navigationTitle("Settings").toolbar { ToolbarItem { Button("Done") { dismiss() } } }
            }
        }
        #if os(macOS)
        .frame(width: 720, height: 780)
        #endif
    }
}
struct LegalView: View { var title: String; var text: String; var body: some View { ScrollView { Text(text).padding(28).frame(maxWidth: 700, alignment: .leading) }.navigationTitle(title) } }
struct AdvancedSettingsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Form {
            Section("Streaming") { NavigationLink("Manage sources") { SourcesView() } }
            Section("Twitch application settings") {
                NavigationLink("Set Up Twitch Connection") { TwitchRegistrationTutorial(editExisting: true) }
                DisclosureGroup("Legacy browser sign-in") {
                    TextField("Legacy browser Client ID", text: $model.clientID)
                    TextField("Registered redirect URI", text: $model.redirect)
                    Button("Use legacy browser sign-in") { Task { await model.auth.loginWithBrowser(configuration: model.configuration) } }.disabled(model.configuration.clientID.isEmpty)
                    Text("Legacy browser sign-in cannot renew automatically. Use only with a Confidential app registration.").font(.caption).foregroundStyle(.secondary)
                }
            }.accessibilityIdentifier("oauth.advanced")
        }
        #if !os(tvOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("Advanced")
    }
}
struct SourcesView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: StreamingSource?
    @State private var adding = false
    @State private var removing: StreamingSource?
    @State private var testing: Set<UUID> = []
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Label(model.sources.active.map { "Using \($0.name)" } ?? "Add your first source", systemImage: "server.rack")
                        .font(.title2.bold()).accessibilityIdentifier("sources.current")
                    Text("Sources are tried from top to bottom. Change their order to choose your fallback chain. Configuration and order sync through iCloud.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let error { Notice(error) }
                if model.sources.sources.isEmpty {
                    Button { adding = true } label: { Label("Add", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("sources.add")
                }
                ForEach(model.sources.sources) { source in
                    VStack(alignment: .leading, spacing: 16) {
                        Button { perform { try model.sources.select(source.id) } } label: {
                            HStack(spacing: 14) {
                                Image(systemName: source.id == model.sources.activeID ? "checkmark.circle.fill" : "circle")
                                    .font(.title2).foregroundStyle(source.id == model.sources.activeID ? TwitchyTheme.accent : Color.secondary)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(source.name).font(.headline).foregroundStyle(.primary)
                                    Text(source.playbackKind.title + " · " + (source.baseURL.host ?? "")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text("Priority \(sourcePosition(source.id))").font(.caption).foregroundStyle(.secondary)
                                if source.id == model.sources.activeID { Text("Primary").font(.caption.bold()).foregroundStyle(TwitchyTheme.accent) }
                            }.frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(!source.enabled).accessibilityIdentifier("sources.select.\(source.name)")
                        HStack(spacing: 8) {
                            Image(systemName: source.enabled ? (model.sources.availability[source.id] == false ? "wifi.slash" : "network") : "pause.circle")
                            Text(!source.enabled ? "Disabled" : source.playbackKind != .twitchyServer ? source.connectionStatus : model.sources.isChecking ? "Checking…" : model.sources.availability[source.id].map { $0 ? "Available" : "Unavailable" } ?? "Not checked yet")
                            if source.id == model.sources.fallbackID { Text("· In use").foregroundStyle(TwitchyTheme.accent) }
                            Spacer()
                        }.font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button { editing = source } label: { Label("Edit", systemImage: "pencil").frame(maxWidth: .infinity, minHeight: 36) }
                                .accessibilityIdentifier("sources.edit.\(source.name)")
                            Button {
                                if source.playbackKind == .twitchProxy { editing = source; return }
                                testing.insert(source.id)
                                Task { await model.sources.test(source.id); testing.remove(source.id) }
                            } label: { Label(testing.contains(source.id) ? "Checking…" : "Check", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 36) }
                                .disabled(!source.enabled || testing.contains(source.id)).accessibilityIdentifier("sources.check.\(source.name)")
                        }.buttonStyle(.bordered)
                        HStack {
                            Button("Move Up", systemImage: "arrow.up") { perform { try model.sources.move(source.id, by: -1) } }.disabled(model.sources.sources.first?.id == source.id).accessibilityIdentifier("sources.up." + source.name).accessibilityValue("Priority \(sourcePosition(source.id))")
                            Button("Move Down", systemImage: "arrow.down") { perform { try model.sources.move(source.id, by: 1) } }.disabled(model.sources.sources.last?.id == source.id).accessibilityIdentifier("sources.down." + source.name).accessibilityValue("Priority \(sourcePosition(source.id))")
                        }.buttonStyle(.bordered)
                        DisclosureGroup("Details") {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(source.endpointLabel).font(.caption).textSelection(.enabled)
                                if let version = source.serverVersion { Text("Server \(version)").font(.caption) }
                                if let caps = source.capabilities {
                                    Text([caps.live ? "Live" : nil, caps.vod ? "Videos" : nil, caps.clips ? "Clips" : nil, caps.downloads ? "Downloads" : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption)
                                }
                                Text(source.connectionStatus).font(.caption).foregroundStyle(.secondary)
                                Toggle("Enabled", isOn: Binding(get: { source.enabled }, set: { enabled in
                                    var copy = source; copy.enabled = enabled; perform { try model.sources.upsert(copy) }
                                }))
                                Button("Remove source", role: .destructive) { removing = source }.buttonStyle(.borderless)
                                    .frame(minHeight: 44)
                            }.padding(.top, 12)
                        }.font(.subheadline).foregroundStyle(.secondary)
                    }.padding(20).background(TwitchyTheme.secondary, in: RoundedRectangle(cornerRadius: 20))
                }
            }.padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(TwitchyTheme.background)
        .navigationTitle("Sources")
        .toolbar {
            if !model.sources.sources.isEmpty {
                ToolbarItem { Button { adding = true } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("sources.add") }
            }
        }
        .animation(model.personal.data.preferences.reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.sources.activeID)
        .animation(model.personal.data.preferences.reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.sources.isChecking)
        .task { await model.sources.refreshAvailability() }
        .sheet(isPresented: $adding) { AddSourceView() }.sheet(item: $editing) { source in
            if source.playbackKind == .twitchyServer { SourceEditor(source: source) }
            else { PlaybackSourceEditor(kind: source.playbackKind, source: source) }
        }
        .confirmationDialog("Remove \(removing?.name ?? "server")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove source", role: .destructive) { if let removing { perform { try model.sources.remove(removing.id) }; self.removing = nil } }
        }
    }
    private func sourcePosition(_ id: UUID) -> Int { (model.sources.sources.firstIndex { $0.id == id } ?? 0) + 1 }
    private func perform(_ action: () throws -> Void) { do { try action(); error = nil } catch { self.error = error.localizedDescription } }
}
struct SourceEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let source: StreamingSource?
    @State private var name = ""
    @State private var url = ""
    @State private var localHTTP = false
    @State private var authenticate = false
    @State private var token = ""
    @State private var error: String?
    init(source: StreamingSource?) {
        self.source = source
        _name = State(initialValue: source?.name ?? "")
        _url = State(initialValue: source?.baseURL.absoluteString ?? "")
        _localHTTP = State(initialValue: source?.allowLocalHTTP ?? false)
        _authenticate = State(initialValue: source?.usesAuthentication ?? false)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("Name", text: $name).accessibilityIdentifier("sources.name").autocorrectionDisabled()
                    TextField("https://your-server.com", text: $url).accessibilityIdentifier("sources.url")
                        #if os(iOS)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        #endif
                }
                Section("Access") {
                    Toggle("Access token required", isOn: $authenticate)
                    if authenticate {
                        SecureField(source == nil ? "Server access token" : "New token (blank keeps existing)", text: $token)
                        Text("Use the token from your server.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    DisclosureGroup("Advanced") {
                        Toggle("Allow HTTP on your local network", isOn: $localHTTP)
                        Text("Only for local development servers. Never enter Twitch credentials here.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let error { Notice(error) }
            }
            #if !os(tvOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle(source == nil ? "Add Twitchy Server" : "Edit Twitchy Server")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || url.isEmpty)
                        .accessibilityIdentifier("sources.save")
                }
            }
        }
        #if os(macOS)
        .frame(width: 600, height: 520)
        #endif
    }
    private func save() {
        do {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else { throw ClientError.message("Give your server a name.") }
            let validated = try SourceURL.validate(url, allowLocalHTTP: localHTTP)
            var value = source ?? StreamingSource(name: trimmedName, baseURL: validated)
            value.name = trimmedName; value.baseURL = validated; value.allowLocalHTTP = localHTTP; value.usesAuthentication = authenticate
            if value.baseURL != source?.baseURL { value.capabilities = nil; value.serverVersion = nil; value.lastSuccessfulCheck = nil; value.connectionStatus = "Not tested" }
            let credential: String? = !authenticate ? "" : (!token.isEmpty ? token : nil)
            if authenticate, source?.usesAuthentication != true, token.isEmpty { throw ClientError.message("Enter the access token from your server.") }
            try model.sources.upsert(value, credential: credential)
            Task { await model.sources.refreshAvailability(force: true) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

}

// MARK: - M7 Home sections editor

struct HomeSectionsSettingsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var personal = model.personal
        let ordered = HomeSection.ordered(order: personal.data.preferences.homeSectionsOrder)
        List {
            Section {
                ForEach(ordered, id: \.rawValue) { section in
                    HStack {
                        Text(section.label)
                        Spacer()
                        Toggle("Show \(section.label)", isOn: Binding(
                            get: { !personal.data.preferences.hiddenHomeSections.contains(section.rawValue) },
                            set: { shown in
                                personal.data.preferences.hiddenHomeSections = shown
                                    ? personal.data.preferences.hiddenHomeSections.filter { $0 != section.rawValue }
                                    : personal.data.preferences.hiddenHomeSections + [section.rawValue]
                            }))
                        .labelsHidden()
                        .accessibilityLabel("Show \(section.label) on Home")
                    }
                }
                .onMove { offsets, destination in
                    var raw = ordered.map(\.rawValue)
                    raw.move(fromOffsets: offsets, toOffset: destination)
                    personal.data.preferences.homeSectionsOrder = raw
                }
            } footer: {
                Text("Drag to reorder Home sections, or turn a section off to hide it. Empty sections stay hidden automatically.")
            }
            Section {
                Button("Reset to default order") {
                    personal.data.preferences.homeSectionsOrder = []
                    personal.data.preferences.hiddenHomeSections = []
                }
            }
        }
        .navigationTitle("Home sections")
        #if os(iOS)
        .toolbar { EditButton() }
        #endif
    }
}

// MARK: - M7 Backup & restore

struct BackupFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var exporting = false
    @State private var importing = false
    @State private var pendingImport: BackupDocument?
    @State private var message: String?
    var body: some View {
        Form {
            Section("Export") {
                Button("Export backup…") { exporting = true }
                Text("Exports preferences, favourites, bookmarks, followed games, saved filters, pinned/hidden channels, recent searches and watch history as a JSON file (backup format version \(BackupDocument.currentVersion)).")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Excluded: Twitch sign-in tokens, source access tokens, proxy configuration, and your Twitch Client ID (not secret, but left out so the file carries no account configuration).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Restore") {
                Button("Import backup…") { importing = true }
                Text("Importing replaces preferences and the personal data listed above. Sign-in, Client ID and sources stay unchanged. You'll be asked to confirm first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message { Section { Notice(message) } }
        }
        .navigationTitle("Backup & restore")
        .fileExporter(isPresented: $exporting,
                      document: BackupFileDocument(data: (try? BackupDocument(personal: model.personal.data).encoded()) ?? Data()),
                      contentType: .json,
                      defaultFilename: "Twitchy-backup") { result in
            switch result {
            case .success: message = "Backup exported."
            case .failure(let error): message = "Export failed: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                do {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    pendingImport = try BackupDocument.decoded(from: Data(contentsOf: url))
                } catch {
                    message = "Import failed: \(error.localizedDescription)"
                }
            case .failure(let error):
                message = "Import failed: \(error.localizedDescription)"
            }
        }
        .confirmationDialog("Restore this backup?",
                            isPresented: Binding(get: { pendingImport != nil },
                                                 set: { if !$0 { pendingImport = nil } }),
                            titleVisibility: .visible) {
            Button("Restore backup", role: .destructive) {
                if let pendingImport {
                    model.personal.data = pendingImport.applied(to: model.personal.data)
                    message = "Backup restored."
                }
                pendingImport = nil
            }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: {
            Text(pendingImport?.summary ?? "")
        }
    }
}

// MARK: - M7 Diagnostics

struct DiagnosticsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false
    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
    private var report: String {
        var lines = ["Twitchy diagnostics", "Version: \(appVersion)"]
        lines.append("Account: \(model.auth.session == nil ? "signed out" : "signed in")")
        lines.append("Chat: \(model.chat.status)")
        for row in DiagnosticsFormatter.rows(state: model.playback.state.rawValue,
                                             liveDistance: model.playback.liveDistanceSeconds,
                                             latency: model.playback.estimatedLatencySeconds,
                                             stalls: model.playback.stallEpisodeCount,
                                             source: model.playback.providerName,
                                             quality: model.playback.qualityLabel) {
            lines.append("Playback \(row.0): \(row.1)")
        }
        for source in model.sources.sources {
            let health = model.sources.availability[source.id].map { $0 ? "available" : "unavailable" } ?? "not checked"
            lines.append("Source \(source.name): \(source.enabled ? health : "disabled") · \(source.connectionStatus)")
        }
        lines.append("Downloads storage: \(ByteCountFormatter.string(fromByteCount: model.downloads.storageBytes, countStyle: .file))")
        lines.append("Recent errors:")
        if model.diagnostics.entries.isEmpty { lines.append("  (none this session)") }
        for entry in model.diagnostics.entries {
            lines.append("  [\(entry.date.formatted(date: .omitted, time: .standard))] \(entry.category): \(entry.message)")
        }
        return lines.joined(separator: "\n")
    }
    var body: some View {
        List {
            Section("App") {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Account", value: model.auth.session == nil ? "Signed out" : "Signed in")
                LabeledContent("Chat connection", value: model.chat.status)
                LabeledContent("Downloads storage",
                               value: ByteCountFormatter.string(fromByteCount: model.downloads.storageBytes, countStyle: .file))
            }
            Section("Playback") {
                ForEach(Array(DiagnosticsFormatter.rows(state: model.playback.state.rawValue,
                                                        liveDistance: model.playback.liveDistanceSeconds,
                                                        latency: model.playback.estimatedLatencySeconds,
                                                        stalls: model.playback.stallEpisodeCount,
                                                        source: model.playback.providerName,
                                                        quality: model.playback.qualityLabel).enumerated()),
                        id: \.offset) { _, row in
                    LabeledContent(row.0, value: row.1)
                }
            }
            Section("Sources") {
                if model.sources.sources.isEmpty { Text("No sources configured").foregroundStyle(.secondary) }
                ForEach(model.sources.sources) { source in
                    LabeledContent(source.name,
                                   value: source.enabled
                                       ? (model.sources.availability[source.id].map { $0 ? "Available" : "Unavailable" } ?? "Not checked")
                                       : "Disabled")
                }
            }
            Section("Recent errors (this session)") {
                if model.diagnostics.entries.isEmpty {
                    Text("No errors recorded.").foregroundStyle(.secondary)
                }
                ForEach(model.diagnostics.entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.message).font(.callout)
                        Text("\(entry.category) · \(entry.date.formatted(date: .omitted, time: .standard))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !model.diagnostics.entries.isEmpty {
                    Button("Clear log", role: .destructive) { model.diagnostics.clear() }
                }
            }
            Section {
                Button(copied ? "Copied" : "Copy diagnostics report") {
                    #if os(iOS)
                    UIPasteboard.general.string = report
                    #elseif os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                    #endif
                    copied = true
                }
                Text("The report contains versions, connection states and recent error messages only — no tokens, passwords, Client ID, or source credentials.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Diagnostics")
        .task {
            if let error = model.playback.error { model.diagnostics.record("Playback", error) }
            if let error = model.chat.error { model.diagnostics.record("Chat", error) }
            if let error = model.sources.error { model.diagnostics.record("Sources", error) }
            if let error = model.auth.error { model.diagnostics.record("Account", error) }
        }
    }
}


#Preview { SettingsView().environment(AppModel()) }

#endif
