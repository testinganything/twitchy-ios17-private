import SwiftUI
import AVKit
import TwitchyCore
import TwitchyAPI
import TwitchyDesignSystem

enum Destination: String, CaseIterable, Identifiable {
    case home = "Home", top = "Top", channels = "Channels", search = "Search", downloads = "Downloads", profile = "Profile"
    var id: String { rawValue }
    var icon: String { switch self { case .home: "house"; case .top: "chart.bar"; case .channels: "person.2"; case .search: "magnifyingglass"; case .downloads: "arrow.down.circle"; case .profile: "person.crop.circle" } }
}
struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var destination: Destination? = .home
    #if os(macOS)
    @State private var showingCompanion = false
    @AppStorage(DiscordPresence.enabledKey) private var discordEnabled = false
    @AppStorage(DiscordPresence.applicationIDKey) private var discordApplicationID = ""
    #endif
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        @Bindable var model = model
        Group {
            #if os(macOS)
            macSplit
            #elseif os(tvOS)
            TVRootView()
            #else
            MobileRootView()
            #endif
        }
        .background(TwitchyTheme.background)
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)); try Task.checkCancellation(); model.sampleViewing() }
                catch { return }
            }
        }
        .task {
            guard !model.isDiscoveryFixture else { return }
            #if DEBUG && os(macOS)
            guard ProcessInfo.processInfo.environment["TWITCHY_UI_COMPANION_FIXTURE"] == nil else { return }
            #endif
            #if os(iOS)
            guard !model.isMobileFixture else { return }
            #endif
            #if os(tvOS)
            guard !TVFixtures.enabled else { return }
            #endif
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(45)); try Task.checkCancellation(); await model.sync.sync() }
                catch { return }
            }
        }
        .onChange(of: model.personal.data.oauthSettings) { _, _ in model.applyOAuthSettings() }
        .onChange(of: model.playback.isPaused) { _, _ in model.sampleViewing() }
        .onChange(of: model.playback.state) { _, _ in model.sampleViewing() }
        .task(id: model.personal.interests.map(\.login)) { await model.refreshInterests() }
        #if !os(tvOS)
        .sheet(isPresented: $model.showingSettings) { SettingsView().environment(model) }
        .sheet(isPresented: Binding(get: { !model.personal.data.onboardingComplete }, set: { if !$0 { model.personal.data.onboardingComplete = true } })) { WelcomeView().environment(model) }
        #endif
        .onChange(of: scenePhase) { _, phase in
            #if os(iOS)
            if phase == .active { model.mobile.enterForeground() }
            #endif
            if phase == .active { Task {
                guard model.startupComplete, !model.isDiscoveryFixture else { return }
                await model.restoreLibrary()
                await model.sync.sync()
                await model.refreshInterests()
            } }
            if phase == .background {
                model.chat.disconnect()
                #if os(iOS)
                UIApplication.shared.isIdleTimerDisabled = false
                #endif
                #if os(iOS)
                model.mobile.enterBackground()
                #elseif os(tvOS)
                if !model.playback.pictureInPictureActive { Task { await model.playback.stop() } }
                #endif
            }
        }
        .onChange(of: model.playback.pictureInPictureActive) { _, active in
            #if os(tvOS)
            if !active, scenePhase == .background { Task { await model.playback.stop() } }
            #endif
        }
        .onChange(of: model.auth.status) { _, _ in Task { if model.startupComplete { await model.refresh() } } }
        .onChange(of: model.auth.session?.accessToken) { _, _ in Task { if model.startupComplete { await model.refresh() } } }
        .onChange(of: model.sources.selected?.baseURL) { _, _ in
            #if os(macOS)
            if !model.isOfflinePlayback { model.stopDesktopPlayback() }
            #elseif os(iOS)
            model.mobile.sourceChanged()
            #else
            Task { await model.playback.stop() }
            #endif
        }
        .onChange(of: model.sources.activeID) { _, _ in
            model.personal.data.preferences.preferredQuality = "auto"
            #if os(macOS)
            if !model.isOfflinePlayback { model.stopDesktopPlayback() }
            #elseif os(iOS)
            model.mobile.sourceChanged()
            #else
            Task { await model.playback.stop() }
            #endif
        }
    }
    #if os(macOS)
    private var macSplit: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.selectedChannel == nil ? destination : nil }, set: { value in
                // List deselects its row when a watch/channel route opens. That
                // nil write must not dismiss the route that triggered it.
                guard let value else { return }
                model.selectedChannel = nil; destination = value
            })) {
                Section { HStack { BrandMark(); Text("Twitchy").font(.title2.bold()) }.padding(.vertical, 14) }
                Section {
                    ForEach(Destination.allCases) { item in
                        Label(item.rawValue, systemImage: item.icon).tag(item)
                            .accessibilityIdentifier("nav.\(item.rawValue.lowercased())")
                    }
                }
            }
            .listStyle(.sidebar).navigationTitle("Twitchy")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 14) {
                    if model.nowPlaying != nil { DesktopNowPlayingView() }
                    HStack {
                        Button { model.showingSettings = true } label: {
                            Label("Settings", systemImage: "gearshape").frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain).accessibilityIdentifier("settings.open")
                        Button { showingCompanion = true } label: { Image(systemName: "tv") }
                            .buttonStyle(.plain).accessibilityLabel("Companion Mode").accessibilityIdentifier("companion.open")
                    }
                }.padding(16).background(.bar)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            NavigationStack {
                Group {
                    if let selection = model.selectedChannel {
                        if let item = model.offlineDownload, selection.offlineDownloadID == item.id { DesktopOfflineWatchView(item: item) }
                        else { ChannelDetail(selection: selection).id(selection.id) }
                    } else if model.isOffline && (destination == nil || [.home, .top, .channels, .search].contains(destination!)) {
                        OfflineDiscoveryView { destination = .downloads }
                    } else if destination == .home || destination == nil {
                        MacHomeView()
                    } else { screen(destination!) }
                }
                .toolbar {
                    if destination != .search || model.selectedChannel != nil {
                    ToolbarItem(placement: .automatic) {
                        Button { model.selectedChannel = nil; destination = .search } label: {
                            Label("Search streamers, games or categories", systemImage: "magnifyingglass")
                        }.keyboardShortcut("k", modifiers: .command).accessibilityIdentifier("search.open")
                    }
                    }
                }
            }
        }
        .opacity(showingCompanion ? 0 : 1)
        .accessibilityHidden(model.desktopFullscreen || showingCompanion)
        .allowsHitTesting(!model.desktopFullscreen && !showingCompanion)
        .overlay {
            if model.desktopFullscreen {
                DesktopWatchPlayer(theater: Binding(get: { model.desktopTheater }, set: { model.desktopTheater = $0 }), fullscreenPresentation: true)
                    .background(.black).ignoresSafeArea()
            }
        }
        .overlay {
            if showingCompanion {
                CompanionView(close: { showingCompanion = false })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .toolbar(model.desktopFullscreen || showingCompanion ? .hidden : .automatic, for: .windowToolbar)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === model.desktopPlayerSurface.view.window else { return }
            model.desktopFullscreen = false
        }
        .frame(minWidth: 940, minHeight: 640)
        .task(id: model.playback.playbackID) {
            while model.nowPlaying != nil && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)); try Task.checkCancellation(); model.saveDesktopPosition() }
                catch { return }
            }
        }
        .task {
            while !Task.isCancelled {
                updateDiscordPresence()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
        .onChange(of: model.discordViewing) { _, _ in updateDiscordPresence() }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.timeJumpedNotification)) { notification in
            guard let item = notification.object as? AVPlayerItem, item === model.playback.player.currentItem else { return }
            updateDiscordPresence()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { notification in
            guard model.discordViewing?.recordingKind != nil,
                  let item = notification.object as? AVPlayerItem, item === model.playback.player.currentItem else { return }
            model.discordPresence.stopWatching()
        }
        .onChange(of: discordEnabled) { _, _ in updateDiscordPresence() }
        .onChange(of: discordApplicationID) { _, _ in updateDiscordPresence() }
        .onChange(of: model.playback.state) { _, state in if state == .failed { model.retryDesktopPlaybackIfNeeded() } }
        .onDisappear { model.stopDesktopPlayback() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.stopDesktopPlayback() }
    }
    private func updateDiscordPresence() {
        let bundledID = DiscordPresence.defaultApplicationID
        let viewing = model.discordViewing
        var progress: DiscordPresence.Progress?
        if let viewing, viewing.playing, viewing.recordingKind != nil, let item = model.playback.player.currentItem {
            progress = .init(position: model.playback.player.currentTime().seconds, duration: item.duration.seconds)
        }
        model.discordPresence.update(enabled: discordEnabled, applicationID: bundledID.isEmpty ? discordApplicationID : bundledID,
                                     viewing: viewing, progress: progress)
    }
    #endif
    #if !os(tvOS)
    private var split: some View {
        NavigationSplitView {
            List(selection: $destination) {
                Section { HStack { BrandMark(); Text("Twitchy").font(.title2.bold()) }.padding(.vertical, 14) }
                Section { ForEach(Destination.allCases) { item in Label(item.rawValue, systemImage: item.icon).tag(item).accessibilityIdentifier("nav.\(item.rawValue.lowercased())") } }
                Section("Streaming source") { Label(model.sources.active?.name ?? "No source selected", systemImage: "server.rack").font(.caption).foregroundStyle(.secondary) }
            }.navigationTitle("Twitchy").listStyle(.sidebar).navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: { NavigationStack { screen(destination ?? .home) } }
    }
    #endif
    private var tabs: some View {
        TabView { ForEach(Destination.allCases) { item in NavigationStack { screen(item) }.tabItem { Label(item.rawValue, systemImage: item.icon) }.accessibilityIdentifier("nav.\(item.rawValue.lowercased())") } }
    }
    @ViewBuilder private func screen(_ item: Destination) -> some View {
        Group {
            switch item { case .home: HomeView(); case .top: TopView(); case .channels: ChannelsView(); case .search: SearchView(); case .downloads: DownloadsView(); case .profile: ProfileView() }
        }.navigationTitle(item.rawValue)
        #if !os(macOS)
        .toolbar { ToolbarItem { Button { model.showingSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings").accessibilityIdentifier("settings.open") } }
        #endif
    }
}
#if !os(tvOS)
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var sources = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    BrandMark().padding(.top, 30)
                    Text("Twitchy").font(.system(size: 54, weight: .bold, design: .rounded))
                    Text("Your streams. Your way.").font(.title2).foregroundStyle(TwitchyTheme.muted)
                    Divider()
                    Label("Connect your Twitch account", systemImage: "person.crop.circle").font(.headline)
                    Text("Browse live channels, keep up with your follows, and join chat directly through Twitch.").foregroundStyle(.secondary)
                    Label("Bring your streaming source", systemImage: "server.rack").font(.headline)
                    Text("Video comes from your own compatible server. You can connect Twitch and browse before adding a source.").foregroundStyle(.secondary)
                    if model.hasTwitchRegistration {
                        Button("Sign in with Twitch") {
                            model.personal.data.onboardingComplete = true
                            Task { await model.login() }
                        }.buttonStyle(.borderedProminent)
                    } else {
                        NavigationLink("Set Up Twitch Connection") {
                            TwitchRegistrationTutorial(fromWelcome: true)
                        }.buttonStyle(.borderedProminent)
                    }
                    Button("Add a streaming source") { sources = true }.buttonStyle(.bordered)
                    Button("Start browsing") { model.personal.data.onboardingComplete = true }.accessibilityIdentifier("onboarding.complete")
                    Text("An independent third-party client. Not affiliated with Twitch.").font(.caption).foregroundStyle(.secondary)
                }.padding(36).frame(maxWidth: 600, alignment: .leading)
            }.sheet(isPresented: $sources) { NavigationStack { SourcesView() }.environment(model) }
        }.interactiveDismissDisabled()
        #if os(macOS)
        .frame(width: 640, height: 760)
        #endif
    }
}
#endif
struct LoginPrompt: View {
    @Environment(AppModel.self) private var model
    var body: some View { VStack { EmptyState("Connect with Twitch", detail: "Twitch requires an access token for discovery. Sign in to browse channels and categories, even without a streaming source.", symbol: "person.crop.circle.badge.checkmark"); Button(model.auth.session == nil ? model.twitchConnectTitle : "Reconnect") { Task { if model.auth.session != nil { try? await model.auth.validate(); await model.refresh() }; if model.auth.session == nil { await model.login() } else if model.api == nil { model.showingSettings = true } } }.buttonStyle(.borderedProminent) }.padding(.bottom, 32) }
}
struct HomeView: View {
    @Environment(AppModel.self) private var model
    private var showingSkeleton: Bool {
        model.libraryLoading
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your live lineup").font(.title.bold())
                        Text("Your channels. New discoveries.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await model.restoreLibrary() } } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Refresh streams").disabled(model.loading || showingSkeleton)
                }
                if showingSkeleton { DiscoverySkeleton() }
                if !showingSkeleton {
                if let error = model.error { Notice(error) }
                if model.api == nil { LoginPrompt() }
                else {
                    StreamFilterBar(streams: model.streams + model.followedStreams)
                    ForEach(HomeSection.visible(order: model.personal.data.preferences.homeSectionsOrder,
                                                hidden: model.personal.data.preferences.hiddenHomeSections),
                            id: \.rawValue) { section in
                        homeSection(section)
                    }
                    if model.streamsCursor != nil { Button("Load more streams") { Task { await model.moreStreams() } } }
                    if model.streams.isEmpty && !model.loading { EmptyState("No streams loaded", detail: "Refresh to try Twitch again.") }
                }
                }
            }.padding(24)
        }.refreshable { await model.restoreLibrary() }
    }


    @ViewBuilder private func homeSection(_ section: HomeSection) -> some View {
        switch section {
        case .featured:
            #if os(iOS)
            if let featured = model.recommendedStreams.first ?? model.followedStreams.first ?? model.streams.first {
                VStack(alignment: .leading, spacing: 12) { StreamCard(stream: featured) }
            }
            #else
            EmptyView()
            #endif
        case .recommended:
            if !model.recommendedStreams.isEmpty { StreamSection(title: "For you · Live now", streams: model.browsed(model.recommendedStreams)) }
        case .following:
            if !model.followedStreams.isEmpty { StreamSection(title: "Following · Live now", streams: model.browsed(model.followedStreams)) }
        case .history:
            #if os(tvOS)
            let resumable = model.personal.data.history.filter { $0.contentID != nil && $0.position > 0 }
            if !resumable.isEmpty {
                Text("Continue Watching").font(.title2.bold())
                ForEach(resumable) { entry in Button { model.selectedChannel = .init(login: entry.login, name: entry.title, contentType: entry.contentType, contentID: entry.contentID, resumePosition: entry.position) } label: { Label("\(entry.title) · \(Int(entry.position))s", systemImage: "play.circle") } }
            }
            if !model.personal.data.history.isEmpty { localSection("Recently watched", logins: model.personal.data.history.prefix(8).map(\.login)) }
            #else
            if !model.personal.data.history.isEmpty { WatchHistoryRow() }
            #endif
        case .popular:
            StreamSection(title: "Popular right now", streams: model.browsed(model.streams))
        case .categories:
            Text("Popular categories").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 190))], spacing: 20) { ForEach(StreamBrowsing.sortCategories(model.categories, by: model.categorySort)) { category in NavigationLink { CategoryDetail(category: category) } label: { VStack(alignment: .leading) { DiscoveryImage(URL(string: category.boxArtUrl.replacingOccurrences(of: "{width}", with: "285").replacingOccurrences(of: "{height}", with: "380"))).aspectRatio(0.75, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10)); Text(category.name).font(.headline).lineLimit(1) } }.buttonStyle(.plain)
                .contextMenu { CategoryFollowButton(category: category) } } }
        }
    }
    #if os(tvOS)
    private func localSection(_ title: String, logins: [String]) -> some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.title2.bold()); ScrollView(.horizontal) { HStack { ForEach(logins, id: \.self) { login in Button { model.open(login: login, name: login) } label: { Label(login, systemImage: "person.crop.circle").padding(14).background(TwitchyTheme.secondary, in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain) } } } } }
    #endif
}
struct StreamSection: View {
    @Environment(AppModel.self) private var model
    var title: String; var streams: [TwitchStream]
    var onSelect: ((TwitchStream) -> Void)? = nil
    private var columns: [GridItem] {
        #if os(iOS)
        [GridItem(.adaptive(minimum: model.personal.data.preferences.thumbnails.gridMinimumWidth, maximum: 440))]
        #else
        [GridItem(.adaptive(minimum: 270, maximum: 440))]
        #endif
    }
    var body: some View { VStack(alignment: .leading, spacing: 16) { Text(title).font(.title2.bold()); LazyVGrid(columns: columns, spacing: model.personal.data.preferences.density.gridSpacing) { ForEach(streams) { StreamCard(stream: $0, onSelect: onSelect) } } } }
}
struct StreamCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stream: TwitchStream
    var onSelect: ((TwitchStream) -> Void)? = nil
    @State private var hovered = false
    var body: some View {
        Button {
            if let onSelect { onSelect(stream); return }
            #if os(iOS)
            model.mobile.start(.init(login: stream.userLogin, name: stream.userName, broadcasterID: stream.userId), title: stream.title, category: stream.gameName, avatar: model.avatars[stream.userId])
            #else
            model.open(login: stream.userLogin, name: stream.userName, id: stream.userId)
            #endif
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                DiscoveryImage(stream.thumbnail).aspectRatio(16 / 9, contentMode: .fit).overlay(alignment: .topLeading) { Text("LIVE").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 5).background(TwitchyTheme.live, in: RoundedRectangle(cornerRadius: 5)).foregroundStyle(.black).padding(10) }.overlay(alignment: .bottomLeading) { Text("\(stream.viewerCount.formatted()) viewers").font(.caption).padding(6).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4)).padding(10) }.clipShape(RoundedRectangle(cornerRadius: 12))
                Text(stream.userName).font(.headline).foregroundStyle(.primary)
                Text(stream.title).lineLimit(2).font(.subheadline).foregroundStyle(.primary)
                Text(stream.gameName).font(.caption).foregroundStyle(.secondary)
            }.contentShape(Rectangle()).scaleEffect(hovered && !reduceMotion && !model.personal.data.preferences.reduceMotion ? 1.015 : 1)
        }.buttonStyle(.plain)
        #if !os(tvOS)
        .onHover { value in withAnimation(.easeOut(duration: 0.15)) { hovered = value } }
        #endif
        .accessibilityLabel("\(stream.userName), live, \(stream.title), \(stream.viewerCount) viewers")
    }
}
struct ChannelsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""
    @State private var followedVideos: [Video] = []
    @State private var followedVideosLoaded = false
    private var organisedChannels: [FollowedChannel] {
        let filtered = model.channels.filter {
            filter.isEmpty || $0.broadcasterName.localizedCaseInsensitiveContains(filter)
        }
        let sorted = StreamBrowsing.sortChannels(
            filtered, liveIDs: Set(model.followedStreams.map(\.userId)), by: model.channelSort)
        return ChannelOrganisation.organise(sorted, login: \.broadcasterLogin,
                                            pinned: model.personal.data.pinnedChannels ?? [],
                                            hidden: model.personal.data.hiddenChannels ?? [])
    }
    var body: some View {
        Group {
            if !model.startupComplete || (model.loading && model.channels.isEmpty) { DiscoverySkeleton(style: .channels).padding(24) }
            else if model.api == nil { LoginPrompt() }
            else {
                List {
                    if let error = model.error { Notice(error) }
                    if model.channels.isEmpty { EmptyState("Your followed channels", detail: "Follow channels on Twitch to see them here.", symbol: "person.2") }
                    if !(model.personal.data.followedGames ?? []).isEmpty {
                        Section("Followed games · Live") {
                            if model.followedGameStreams.isEmpty {
                                Text("No live streams in your followed games right now.").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(model.browsed(model.followedGameStreams)) { stream in
                                Button { model.open(login: stream.userLogin, name: stream.userName, id: stream.userId) } label: {
                                    HStack { VStack(alignment: .leading) { Text(stream.userName).font(.headline); Text(stream.gameName).font(.caption).foregroundStyle(.secondary) }; Spacer(); Text("LIVE · \(stream.viewerCount.formatted())").font(.caption.bold()).foregroundStyle(TwitchyTheme.live) }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    Section {
                        ChannelSortMenu()
                    }
                    ForEach(organisedChannels) { channel in
                        let live = model.followedStreams.first { $0.userId == channel.id }
                        Button { model.open(login: channel.broadcasterLogin, name: channel.broadcasterName, id: channel.id) } label: {
                            HStack { DiscoveryImage(model.avatars[channel.id], symbol: "person.crop.circle").frame(width: model.personal.data.preferences.density.avatarSize, height: model.personal.data.preferences.density.avatarSize).clipShape(Circle()); VStack(alignment: .leading) { Text(channel.broadcasterName).font(.headline); Text(live?.gameName ?? "Offline").font(.caption).foregroundStyle(.secondary) }; Spacer(); if let live { Text("LIVE · \(live.viewerCount.formatted())").font(.caption.bold()).foregroundStyle(TwitchyTheme.live) } }
                        }.buttonStyle(.plain).padding(.vertical, model.personal.data.preferences.density.rowPadding)
                        .contextMenu {
                            Button(model.personal.data.favorites.contains(channel.broadcasterLogin.lowercased()) ? "Remove favourite" : "Favourite channel",
                                   systemImage: model.personal.data.favorites.contains(channel.broadcasterLogin.lowercased()) ? "star.slash" : "star") {
                                model.personal.favorite(channel.broadcasterLogin.lowercased())
                            }
                            Button((model.personal.data.pinnedChannels ?? []).contains(channel.broadcasterLogin.lowercased()) ? "Unpin channel" : "Pin channel",
                                   systemImage: "pin") { model.personal.togglePinned(channel.broadcasterLogin) }
                            Button("Hide channel", systemImage: "eye.slash", role: .destructive) {
                                model.personal.toggleHidden(channel.broadcasterLogin)
                            }
                        }
                    }
                    if model.channelsCursor != nil { Button("Load more channels") { Task { await model.moreChannels() } } }
                    if !(model.personal.data.hiddenChannels ?? []).isEmpty {
                        Section("Hidden channels") {
                            ForEach(model.personal.data.hiddenChannels ?? [], id: \.self) { login in
                                HStack { Text(login); Spacer(); Button("Unhide") { model.personal.toggleHidden(login) } }
                            }
                        }
                    }
                    if !followedVideos.isEmpty {
                        Section("Latest VODs from followed channels") {
                            ForEach(followedVideos) { video in
                                Button { model.selectedChannel = .init(login: video.userLogin, name: video.userName ?? video.userLogin, contentType: "vod", contentID: video.id) } label: {
                                    HStack { DiscoveryImage(URL(string: video.thumbnailUrl.replacingOccurrences(of: "%{width}", with: "320").replacingOccurrences(of: "%{height}", with: "180"))).frame(width: model.personal.data.preferences.thumbnails.rowThumbnailWidth, height: model.personal.data.preferences.thumbnails.rowThumbnailWidth * 9 / 16).clipShape(RoundedRectangle(cornerRadius: 8)); VStack(alignment: .leading, spacing: 3) { Text(video.title).font(.subheadline).lineLimit(2); Text(video.userName ?? video.userLogin).font(.caption).foregroundStyle(.secondary) } }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.searchable(text: $filter, prompt: "Filter followed channels").refreshable { await model.refresh(); followedVideosLoaded = false }
                .task(id: (model.personal.data.followedGames ?? []).map(\.gameID).joined(separator: ",")) {
                    await model.refreshFollowedGameStreams()
                }
                .task(id: model.channels.map(\.id).joined(separator: ",")) {
                    guard !followedVideosLoaded, let api = model.api, !model.channels.isEmpty else { return }
                    followedVideos = await api.followedVideos(channelIDs: model.channels.map(\.id))
                    followedVideosLoaded = true
                }
            }
        }
    }
}
struct CategoryDetail: View {
    @Environment(AppModel.self) private var model
    let category: TwitchCategory
    @State private var streams: [TwitchStream] = []
    @State private var cursor: String?
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack { CategoryFollowButton(category: category); Spacer() }
                StreamFilterBar(streams: streams)
                if let error { Notice(error) }
                StreamSection(title: category.name, streams: model.browsed(streams))
                if cursor != nil { Button("Load more") { Task { await load(more: true) } } }
            }.padding(24)
        }.navigationTitle(category.name).task { await load(more: false) }
    }
    private func load(more: Bool) async { do { guard let api = model.api else { return }; let page = try await api.streams(gameID: category.id, after: more ? cursor : nil); streams = more ? streams + page.data : page.data; cursor = page.pagination?.cursor } catch { self.error = error.localizedDescription } }
}
#Preview { RootView().environment(AppModel()) }

struct DiscoveryImage: View {
    let url: URL?
    var symbol = "play.rectangle"
    init(_ url: URL?, symbol: String = "play.rectangle") { self.url = url; self.symbol = symbol }
    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else if phase.error != nil || url == nil {
                Rectangle().fill(TwitchyTheme.secondary)
                    .overlay { Image(systemName: symbol).foregroundStyle(.secondary) }
            } else {
                Rectangle().fill(TwitchyTheme.secondary).modifier(DiscoveryShimmer())
            }
        }.clipped()
    }
}

struct DiscoverySkeleton: View {
    enum Style { case home, channels }
    var style: Style = .home
    private var minimumWidth: CGFloat {
        #if os(tvOS)
        380
        #elseif os(macOS)
        270
        #else
        155
        #endif
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if style == .home {
                #if os(iOS)
            card
                #else
                HStack(alignment: .center, spacing: 32) {
                    mediaPlaceholder.frame(maxWidth: 850)
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Channel name").font(.title.bold())
                        Text("Stream title goes here").font(.headline)
                        Text("Category").font(.subheadline)
                    }.redacted(reason: .placeholder).modifier(DiscoveryShimmer())
                    Spacer()
                }
                #endif
            Text("Popular right now").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth, maximum: 520))], spacing: 24) {
                ForEach(0..<4) { _ in card }
            }
            Text("Popular categories").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 190))], spacing: 20) {
                ForEach(0..<3) { _ in
                    RoundedRectangle(cornerRadius: 10).fill(TwitchyTheme.secondary)
                        .aspectRatio(0.75, contentMode: .fit).modifier(DiscoveryShimmer())
                }
            }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth))], spacing: 24) {
                    ForEach(0..<8) { _ in
                        HStack(spacing: 16) {
                            Circle().fill(TwitchyTheme.secondary).frame(width: 64, height: 64)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Channel name").font(.headline)
                                Text("Channel details").font(.subheadline)
                            }.redacted(reason: .placeholder)
                            Spacer()
                        }.modifier(DiscoveryShimmer())
                    }
                }
            }
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel(style == .home ? "Loading streams" : "Loading channels")
            .accessibilityIdentifier(style == .home ? "home.skeleton" : "channels.skeleton")
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 12).fill(TwitchyTheme.secondary).aspectRatio(16 / 9, contentMode: .fit)
            Text("Channel name").font(.headline)
            Text("Stream title goes here").font(.subheadline).lineLimit(2)
            Text("Category").font(.caption)
        }.redacted(reason: .placeholder).modifier(DiscoveryShimmer())
    }
    private var mediaPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12).fill(TwitchyTheme.secondary)
            .aspectRatio(16 / 9, contentMode: .fit).modifier(DiscoveryShimmer())
    }
}

struct OfflineDiscoveryView: View {
    @Environment(AppModel.self) private var model
    var goToDownloads: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 24) {
            Text("You’re offline").font(.largeTitle.bold()).multilineTextAlignment(.center)
                .accessibilityIdentifier("discovery.offline")
            #if os(tvOS)
            Button("Try again") { Task { await model.restoreLibrary() } }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("discovery.retry")
            #else
            if let goToDownloads {
                Button("Go to Downloads", action: goToDownloads)
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("home.downloads")
            }
            #endif
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(32)
            .background(TwitchyTheme.background).accessibilityElement(children: .contain)
    }
}

struct DiscoveryShimmer: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moving = false
    private var animated: Bool { !reduceMotion && !model.personal.data.preferences.reduceMotion }
    func body(content: Content) -> some View {
        content.overlay {
            if animated {
                GeometryReader { geometry in
                    LinearGradient(colors: [.clear, .white.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geometry.size.width * 0.6)
                        .offset(x: moving ? geometry.size.width : -geometry.size.width * 0.6)
                        .animation(.linear(duration: 1.35).repeatForever(autoreverses: false), value: moving)
                        .onAppear { moving = true }
                }.mask(content).allowsHitTesting(false)
            }
        }
    }
}

struct TwitchRegistrationTutorial: View {
    private enum Step: Int {
        case openConsole = 1, configure, enterID, signIn

        var title: String {
            switch self {
            case .openConsole: "Open the Twitch Developer Console"
            case .configure: "Configure your Twitch application"
            case .enterID: "Save your Client ID"
            case .signIn: "Sign in with Twitch"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.openConsole
    @State private var input = ""
    @State private var copied = false
    @FocusState private var enteringID: Bool
    var fromWelcome = false
    var editExisting = false

    private let console = URL(string: "https://dev.twitch.tv/console/apps")!
    private var currentStep: Step { model.hasTwitchRegistration && !editExisting ? .signIn : step }

    var body: some View {
        #if os(tvOS)
        TVPage(title: "Set Up Twitch Connection", backButton: true) {
            HStack(alignment: .top, spacing: 60) {
                content
                if let url = helpURL {
                    VStack(spacing: 16) {
                        TVQRCode(value: url.absoluteString, label: "Scan to open on your phone")
                            .frame(width: 250, height: 250)
                        Text("Scan with your phone").foregroundStyle(.secondary)
                    }
                }
            }
        }
        #else
        ScrollView {
            content.padding(28).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .navigationTitle("Set Up Twitch Connection")
        #endif
    }

    private var helpURL: URL? {
        switch currentStep {
        case .openConsole: console
        case .configure: URL(string: AppModel.twitchCallback)
        default: nil
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Step \(currentStep.rawValue) of 4").font(.subheadline).foregroundStyle(.secondary)
            Text(currentStep.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            switch currentStep {
            case .openConsole:
                Text("Sign in with your Twitch account and enable two-factor authentication if prompted. Under Applications, choose Register Your Application.")
                #if !os(tvOS)
                Link("Open Twitch Developer Console", destination: console)
                #else
                Text("dev.twitch.tv/console/apps").font(.callout).foregroundStyle(.secondary)
                #endif
                Text("Give the application a unique name, for example Twitchy followed by your username.")
                Text("Sharing one Client ID across different applications violates Twitch’s developer rules. Use your own registration.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Next: OAuth Redirect URL") { step = .configure }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("oauth.next")
                Button("I already have a Client ID") { step = .enterID }
                Button("Check iCloud for an existing setup") { Task { await model.sync.sync(); model.applyOAuthSettings() } }
                    .disabled(model.sync.cloud.isSyncing)
            case .configure:
                Text("In OAuth Redirect URLs, paste this address, then select Add.")
                Text(AppModel.twitchCallback)
                    .font(.callout.monospaced())
                    #if !os(tvOS)
                    .textSelection(.enabled)
                    #endif
                    .accessibilityIdentifier("oauth.redirectURL")
                #if !os(tvOS)
                Button(copied ? "Copied" : "Copy Redirect URL") { copyRedirect() }
                    .buttonStyle(.bordered)
                #else
                Text("Open the address on your phone with the QR code, then copy it from the browser.")
                    .font(.callout).foregroundStyle(.secondary)
                #endif
                Text("Choose Application Integration for Category and Public for Client Type. Complete the verification and select Create.")
                Button("Next: Client ID") { step = .enterID }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("oauth.next")
                Button("Previous step") { step = .openConsole }
            case .enterID:
                Text("Back in the application list, choose Manage. Copy the Client ID and paste it here.")
                TextField("Public Twitch Client ID", text: $input)
                    #if !os(tvOS)
                    .textFieldStyle(.roundedBorder)
                    #endif
                    #if os(iOS) || os(tvOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    #endif
                    .focused($enteringID)
                    .accessibilityIdentifier("oauth.clientID")
                Button("Save Client ID") {
                    enteringID = false
                    model.saveTwitchRegistration(input)
                    step = .signIn
                    Task { await model.sync.sync() }
                }
                .disabled(OAuthAppSettings.usableClientID(input).isEmpty)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("oauth.saveClientID")
                Text("Your Client ID syncs through iCloud to devices on the same Apple Account.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Previous step") { step = .configure }
            case .signIn:
                Label("Twitch Client ID configured", systemImage: "checkmark.circle")
                    .accessibilityIdentifier("oauth.clientIDConfigured")
                if model.accountSignedIn {
                    Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
                } else {
                    Text("Authorize Twitchy on this device. Your other devices can use the same Client ID and go straight to sign-in.")
                    Button("Sign in with Twitch") {
                        dismiss()
                        if fromWelcome { model.personal.data.onboardingComplete = true }
                        Task { await model.login(presentSettings: fromWelcome) }
                    }.buttonStyle(.borderedProminent)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    #if !os(tvOS)
    private func copyRedirect() {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AppModel.twitchCallback, forType: .string)
        #else
        UIPasteboard.general.string = AppModel.twitchCallback
        #endif
        copied = true
    }
    #endif
}

// MARK: - M6 browsing depth

/// Top live streams overall (Helix streams, viewer order), with the
/// same persisted filter/sort as every other list.
struct TopView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if model.api == nil { LoginPrompt() }
                else {
                    StreamFilterBar(streams: model.streams)
                    StreamSection(title: "Top live streams", streams: model.browsed(model.streams))
                    if model.streamsCursor != nil {
                        Button("Load more streams") { Task { await model.moreStreams() } }
                    }
                }
            }.padding(24)
        }.refreshable { await model.restoreLibrary() }
    }
}

/// Persisted language/tag/min-viewers filter + sort + saved presets.
/// Applied client-side to discovery, followed, category and Top lists.
struct StreamFilterBar: View {
    @Environment(AppModel.self) private var model
    var streams: [TwitchStream]
    @State private var showingSave = false
    @State private var presetName = ""
    private var prefs: Preferences { model.personal.data.preferences }
    private var isFiltering: Bool {
        !prefs.streamLanguage.isEmpty || !prefs.streamTags.isEmpty || prefs.streamMinimumViewers > 0
    }
    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Language", selection: Binding(
                    get: { prefs.streamLanguage },
                    set: { model.personal.data.preferences.streamLanguage = $0 })) {
                    Text("Any language").tag("")
                    ForEach(StreamLanguages.common, id: \.code) { language in
                        Text(language.name).tag(language.code)
                    }
                }
            } label: {
                Label(prefs.streamLanguage.isEmpty ? "Language"
                      : StreamLanguages.name(for: prefs.streamLanguage),
                      systemImage: "globe")
            }
            Menu {
                let tags = StreamBrowsing.availableTags(in: streams)
                if tags.isEmpty { Text("No tags in this list") }
                ForEach(tags, id: \.self) { tag in
                    Button {
                        var selected = prefs.streamTags
                        if let index = selected.firstIndex(where: { $0.lowercased() == tag.lowercased() }) {
                            selected.remove(at: index)
                        } else { selected.append(tag) }
                        model.personal.data.preferences.streamTags = selected
                    } label: {
                        Label(tag, systemImage: prefs.streamTags.contains {
                            $0.lowercased() == tag.lowercased()
                        } ? "checkmark.circle.fill" : "circle")
                    }
                }
                if !prefs.streamTags.isEmpty {
                    Divider()
                    Button("Clear tags", role: .destructive) {
                        model.personal.data.preferences.streamTags = []
                    }
                }
            } label: {
                Label(prefs.streamTags.isEmpty ? "Tags" : "Tags (\(prefs.streamTags.count))",
                      systemImage: "tag")
            }
            Menu {
                Picker("Minimum viewers", selection: Binding(
                    get: { prefs.streamMinimumViewers },
                    set: { model.personal.data.preferences.streamMinimumViewers = $0 })) {
                    Text("Any viewers").tag(0)
                    ForEach([10, 50, 100, 500, 1000, 5000], id: \.self) { value in
                        Text("\(value.formatted())+").tag(value)
                    }
                }
            } label: { Label("Viewers", systemImage: "person.2") }
            Menu {
                Picker("Sort streams", selection: Binding(
                    get: { prefs.streamSort },
                    set: { model.personal.data.preferences.streamSort = $0 })) {
                    ForEach(StreamSort.allCases, id: \.rawValue) { sort in
                        Text(sort.label).tag(sort.rawValue)
                    }
                }
            } label: { Label(model.streamSort.label, systemImage: "arrow.up.arrow.down") }
            Menu {
                ForEach(model.personal.data.savedFilters ?? []) { filter in
                    Button(filter.name) { model.applySavedFilter(filter) }
                }
                if !(model.personal.data.savedFilters ?? []).isEmpty { Divider() }
                Button("Save current filter…") { showingSave = true }
                ForEach(model.personal.data.savedFilters ?? []) { filter in
                    Button("Delete “\(filter.name)”", role: .destructive) {
                        model.personal.deleteFilter(id: filter.id)
                    }
                }
            } label: { Label("Filters", systemImage: "line.3.horizontal.decrease.circle") }
            if isFiltering {
                Button("Clear") {
                    model.personal.data.preferences.streamLanguage = ""
                    model.personal.data.preferences.streamTags = []
                    model.personal.data.preferences.streamMinimumViewers = 0
                }.font(.caption)
            }
            Spacer()
        }
        .font(.subheadline)
        .alert("Save filter", isPresented: $showingSave) {
            TextField("Name", text: $presetName)
            Button("Save") {
                let name = presetName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                model.personal.saveFilter(SavedStreamFilter(
                    name: name,
                    language: prefs.streamLanguage.isEmpty ? nil : prefs.streamLanguage,
                    tags: prefs.streamTags,
                    minimumViewers: prefs.streamMinimumViewers,
                    sort: model.streamSort))
                presetName = ""
            }
            Button("Cancel", role: .cancel) { presetName = "" }
        } message: {
            Text("Saves the current language, tags, minimum viewers and sort as a reusable preset.")
        }
    }
}

struct ChannelSortMenu: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Menu {
            Picker("Sort followed channels", selection: Binding(
                get: { model.personal.data.preferences.channelSort },
                set: { model.personal.data.preferences.channelSort = $0 })) {
                ForEach(ChannelSort.allCases, id: \.rawValue) { sort in
                    Text(sort.label).tag(sort.rawValue)
                }
            }
        } label: {
            Label("Sort: \(model.channelSort.label)", systemImage: "arrow.up.arrow.down")
                .font(.subheadline)
        }
    }
}

/// Local follow/unfollow for a game/category (Helix has no
/// followed-games endpoint; this never syncs to Twitch).
struct CategoryFollowButton: View {
    @Environment(AppModel.self) private var model
    let category: TwitchCategory
    var body: some View {
        let following = model.personal.isFollowingGame(category.id)
        Button(following ? "Unfollow game (local)" : "Follow game (local)",
               systemImage: following ? "heart.slash" : "heart") {
            model.personal.toggleFollowedGame(FollowedGame(
                gameID: category.id, name: category.name, boxArtURL: category.boxArtUrl))
            Task { await model.refreshFollowedGameStreams() }
        }
    }
}

/// Follow/unfollow with explicit extra authorisation (M6). The
/// user:manage:followed_users scope is requested only when the user
/// taps through the explanation; never automatically.
struct FollowChannelButton: View {
    @Environment(AppModel.self) private var model
    let broadcasterID: String?
    @State private var confirmingAuthorisation = false
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        let following = model.isFollowingChannel(broadcasterID)
        VStack(alignment: .leading, spacing: 4) {
            Button(following ? "Unfollow" : "Follow",
                   systemImage: following ? "heart.slash" : "heart") {
                guard let broadcasterID else { return }
                if model.canManageFollows {
                    busy = true
                    Task {
                        do { try await model.setFollowing(broadcasterID: broadcasterID, following: !following) }
                        catch { self.error = error.localizedDescription }
                        busy = false
                    }
                } else { confirmingAuthorisation = true }
            }
            .buttonStyle(.bordered).disabled(busy || broadcasterID == nil || !model.accountSignedIn)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .confirmationDialog("Allow follow management?", isPresented: $confirmingAuthorisation) {
            Button("Authorise on Twitch") { Task { await model.login(manageFollows: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Following or unfollowing channels needs one extra Twitch permission (user:manage:followed_users). You'll confirm it on Twitch; chat and browsing permissions are unchanged. Afterwards, tap Follow again.")
        }
    }
}

/// Channel About details Helix provides (M6): description, follower
/// total when the scope-gated endpoint allows it, account creation,
/// broadcaster type, language/tags, and teams. Panels and social
/// links are not available from Helix and are not fabricated.
struct ChannelAboutView: View {
    @Environment(AppModel.self) private var model
    let login: String
    let profile: TwitchUser?
    let info: ChannelInfo?
    @State private var followers: Int?
    @State private var teams: [TwitchTeam] = []
    @State private var selectedTeam: TwitchTeam?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(profile?.description.isEmpty == false ? profile!.description
                 : "This channel hasn't added a description.")
                .font(.subheadline).foregroundStyle(.secondary)
            if let followers {
                Label("\(followers.formatted()) followers", systemImage: "person.2")
                    .font(.subheadline)
            }
            if let created = profile?.createdAt {
                Label("On Twitch since \(String(created.prefix(10)))", systemImage: "calendar")
                    .font(.subheadline)
            }
            if let type = profile?.broadcasterType, !type.isEmpty {
                Label(type.capitalized, systemImage: "checkmark.seal").font(.subheadline)
            }
            if let language = info?.broadcasterLanguage, !language.isEmpty {
                Label(StreamLanguages.name(for: language), systemImage: "globe").font(.subheadline)
            }
            if let tags = info?.tags, !tags.isEmpty {
                Text(tags.map { "#\($0)" }.joined(separator: "  "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !teams.isEmpty {
                Text("Teams").font(.headline)
                ForEach(teams) { team in
                    Button { selectedTeam = team } label: {
                        HStack {
                            DiscoveryImage(team.thumbnailUrl.flatMap(URL.init(string:)),
                                           symbol: "person.3")
                                .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(team.teamDisplayName).font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }
            Text("Panels and social links aren't available through Twitch's public API.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: profile?.id ?? login) {
            guard let api = model.api, let id = profile?.id else { return }
            followers = try? await api.followerCount(broadcasterID: id)
            teams = (try? await api.channelTeams(broadcasterID: id)) ?? []
        }
        .sheet(item: $selectedTeam) { team in
            NavigationStack { TeamDetailView(team: team) }
        }
    }
}

struct TeamDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let team: TwitchTeam
    @State private var members: [TwitchTeam.Member] = []
    @State private var info: String?
    var body: some View {
        List {
            if let info, !info.isEmpty { Section { Text(info).font(.subheadline) } }
            Section("Members") {
                if members.isEmpty { Text("Loading members…").foregroundStyle(.secondary) }
                ForEach(members) { member in
                    Button {
                        dismiss()
                        model.open(login: member.userLogin, name: member.userName, id: member.userId)
                    } label: { Text(member.userName) }
                }
            }
        }
        .navigationTitle(team.teamDisplayName)
        .task {
            guard let api = model.api else { return }
            if let full = try? await api.team(name: team.teamName), let full {
                members = full.users ?? []
                info = full.info ?? team.info
            }
        }
    }
}
