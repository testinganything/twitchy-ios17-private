import SwiftUI
import TwitchyCore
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
    #if os(macOS)
    @AppStorage(DiscordPresence.enabledKey) private var discordEnabled = false
    @AppStorage(DiscordPresence.applicationIDKey) private var discordApplicationID = ""
    #endif
    var body: some View {
        @Bindable var model = model
        @Bindable var personal = model.personal
        NavigationStack {
            Form {
                Section("Twitch account") {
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
                Section("Sources") { NavigationLink { SourcesView() } label: { Label("Streaming sources", systemImage: "server.rack") }; Text(model.sources.active?.name ?? "No streaming source selected").foregroundStyle(.secondary) }
                Section("iCloud Sync") {
                    Label(model.sync.cloud.status, systemImage: "icloud")
                    if let date = model.sync.cloud.lastSyncedAt { Text("Last synced \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
                    Button("Sync now") { Task { await model.sync.sync() } }.disabled(model.sync.cloud.isSyncing)
                    Text("Sources and their access tokens, your Twitch Client ID, preferences, searches and watch history sync through your iCloud account. Sign in to Twitch separately on each device. Downloaded files stay on this device.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Playback") {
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
                Section("Appearance") { Toggle("Dark theme", isOn: $personal.data.preferences.darkTheme); Toggle("Reduce animations", isOn: $personal.data.preferences.reduceMotion) }
                Section("Browsing") {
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
                Section {
                    NavigationLink { AdvancedSettingsView() } label: { Label("Advanced", systemImage: "gearshape.2") }
                        .accessibilityIdentifier("settings.advanced")
                }
                Section("About") {
                    Text("Twitchy 0.1.0 (1) · Rafael Reverberi")
                    NavigationLink("Privacy") { LegalView(title: "Privacy", text: "Twitch authentication and metadata go directly to Twitch. Your configured streaming source receives playback and authorized download requests, plus its own credentials. Twitch credentials are never sent to it. Twitch sign-in stays in device-only Keychain entries. With a provisioned iCloud build, sources including their access tokens, preferences, public app settings, recent searches and watch history sync through encrypted private CloudKit records. The offline sync journal is encrypted; imported source tokens enter the source Keychain. Downloads stay local. Viewing time is used locally to rank live channels. No analytics is collected. Chat history is held only in bounded memory.") }
                    NavigationLink("License & acknowledgments") { LegalView(title: "License", text: "Original Twitchy code is licensed under the MIT License. Copyright © 2026 Rafael Reverberi. Permission is granted to use, copy, modify, merge, publish, distribute, sublicense and sell copies subject to preserving the copyright and license notice. Software is provided AS IS without warranty. Uses Apple system frameworks; no third-party runtime packages. Twitchy is not affiliated with or endorsed by Twitch.") }
                    Link("Twitch Developer documentation", destination: URL(string: "https://dev.twitch.tv/docs/")!)
                }
            }
            #if !os(tvOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("Settings").toolbar { ToolbarItem { Button("Done") { dismiss() } } }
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

#Preview { SettingsView().environment(AppModel()) }

#endif
