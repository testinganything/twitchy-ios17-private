import SwiftUI
import TwitchyAPI
import TwitchyDesignSystem

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var kind = "Channels"
    @State private var channels: [SearchChannel] = []
    @State private var categories: [TwitchCategory] = []
    @State private var videos: [Video] = []
    @State private var clips: [Clip] = []
    @State private var cursor: String?
    @State private var error: String?
    @State private var loading = false
    #if os(iOS)
    @State private var searching = false
    @State private var queryBeforeChannel: String?
    #endif
    private var canBrowse: Bool {
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        if MobileFixtures.enabled { return true }
        #endif
        return model.api != nil
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Search for", selection: $kind) { Text("Channels").tag("Channels"); Text("Live channels").tag("Live channels"); Text("Categories").tag("Categories"); Text("Videos").tag("Videos"); Text("Clips").tag("Clips") }.pickerStyle(.segmented)
                if !model.startupComplete { DiscoverySkeleton(style: .channels) }
                else if !canBrowse { LoginPrompt() }
                else if query.isEmpty {
                    HStack {
                        Text("Recent searches").font(.title2.bold())
                        Spacer()
                        if !model.personal.data.recentSearches.isEmpty {
                            Button("Clear all", role: .destructive) { model.personal.clearRecentSearches() }
                                .font(.caption)
                        }
                    }
                    if !model.personal.data.preferences.recentSearchesEnabled {
                        Text("Recent searches are off in Settings.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(model.personal.data.recentSearches, id: \.self) { text in
                        HStack {
                            Button { query = text } label: { Label(text, systemImage: "clock") }
                            Spacer()
                            Button { model.personal.removeRecentSearch(text) } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }.buttonStyle(.plain).accessibilityLabel("Delete recent search \(text)")
                        }
                    }
                    EmptyState("Find your next stream", detail: "Search channels or categories. Videos and clips are searched by category (Twitch has no global video search).", symbol: "magnifyingglass")
                } else {
                    if loading { DiscoverySkeleton(style: .channels) }
                    if let error { Notice(error) }
                    if kind == "Videos" || kind == "Clips" {
                        Text("Twitch does not offer global \(kind.lowercased()) search; showing \(kind.lowercased()) from the best-matching category.").font(.caption).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 400))], spacing: 20) {
                            if kind == "Videos" {
                                ForEach(videos) { video in
                                    Button { model.selectedChannel = .init(login: video.userLogin, name: video.userName ?? video.userLogin, contentType: "vod", contentID: video.id) } label: {
                                        VStack(alignment: .leading, spacing: 5) { DiscoveryImage(URL(string: video.thumbnailUrl.replacingOccurrences(of: "%{width}", with: "640").replacingOccurrences(of: "%{height}", with: "360"))).aspectRatio(16/9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12)); Text(video.title).font(.headline).lineLimit(2); Text(video.userName ?? video.userLogin).font(.caption).foregroundStyle(.secondary) }
                                    }.buttonStyle(.plain)
                                }
                            } else {
                                ForEach(clips) { clip in
                                    Button { model.selectedChannel = .init(login: clip.broadcasterName.lowercased(), name: clip.broadcasterName, contentType: "clip", contentID: clip.id) } label: {
                                        VStack(alignment: .leading, spacing: 5) { DiscoveryImage(URL(string: clip.thumbnailUrl)).aspectRatio(16/9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12)); Text(clip.title).font(.headline).lineLimit(2); Text(clip.broadcasterName).font(.caption).foregroundStyle(.secondary) }
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    } else if kind == "Categories" {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200))]) { ForEach(categories) { category in NavigationLink { CategoryDetail(category: category) } label: { VStack { DiscoveryImage(URL(string: category.boxArtUrl.replacingOccurrences(of: "{width}", with: "285").replacingOccurrences(of: "{height}", with: "380"))).aspectRatio(0.75, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12)); Text(category.name).font(.headline) } }.buttonStyle(.plain) } }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 400))], spacing: 20) {
                            ForEach(channels) { channel in Button { open(channel) } label: { HStack { DiscoveryImage(URL(string: channel.thumbnailUrl), symbol: "person.crop.circle").frame(width: 64, height: 64).clipShape(Circle()); VStack(alignment: .leading, spacing: 5) { Text(channel.displayName).font(.headline); Text(channel.gameName).font(.caption).foregroundStyle(.secondary); Text(channel.isLive ? "LIVE" : "Offline").font(.caption.bold()).foregroundStyle(channel.isLive ? TwitchyTheme.live : TwitchyTheme.muted) }; Spacer() }.padding(12).background(TwitchyTheme.secondary, in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain) }
                        }
                    }
                    if !loading, error == nil, channels.isEmpty, categories.isEmpty, videos.isEmpty, clips.isEmpty { EmptyState("No results", detail: "Try another channel or category name.", symbol: "magnifyingglass") }
                    if cursor != nil { Button("Load more results") { Task { await search(more: true) } } }
                }
            }.padding(24)
        }
        #if os(iOS)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Twitch")
        #elseif os(tvOS)
        .searchable(text: $query, prompt: "Search Twitch")
        #else
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Twitch", text: $query)
                    .textFieldStyle(.plain).submitLabel(.search)
                    .accessibilityIdentifier("search.input")
                    .onSubmit { model.personal.searched(query) }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(12).background(TwitchyTheme.secondary, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 24).padding(.vertical, 12)
            .frame(maxWidth: .infinity).background(.bar)
        }
        #endif
        .task(id: query + kind) {
            channels = []; categories = []; videos = []; clips = []; cursor = nil
            guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(350)); await search(more: false) } catch { }
        }
        #if os(iOS)
        .onChange(of: model.selectedChannel) { _, channel in
            if channel == nil, let previous = queryBeforeChannel {
                query = previous
                queryBeforeChannel = nil
            }
        }
        #endif
        .onSubmit(of: .search) { model.personal.searched(query) }
    }
    private func open(_ channel: SearchChannel) {
        #if os(iOS)
        queryBeforeChannel = query
        searching = false
        query = ""
        #endif
        model.open(login: channel.broadcasterLogin, name: channel.displayName, id: channel.id)
    }
    private func search(more: Bool) async {
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        if MobileFixtures.enabled {
            channels = kind == "Categories" ? [] : MobileFixtures.searchChannels
            categories = []; cursor = nil
            return
        }
        #endif
        guard let api = model.api else { return }
        loading = true; error = nil; let current = query + kind; defer { if current == query + kind { loading = false } }
        do {
            if kind == "Videos" || kind == "Clips" {
                // Helix: videos/clips are scoped by game, not text.
                let matches = try await api.searchCategories(query)
                try Task.checkCancellation(); guard current == query + kind else { return }
                if let category = matches.data.first {
                    if kind == "Videos" { videos = try await api.videos(gameID: category.id, sort: .recent).data }
                    else { clips = try await api.clips(gameID: category.id).data }
                }
                cursor = nil
            }
            else if kind == "Categories" { let page = try await api.searchCategories(query, after: more ? cursor : nil); try Task.checkCancellation(); guard current == query + kind else { return }; categories = more ? categories + page.data : page.data; cursor = page.pagination?.cursor }
            else { let page = try await api.searchChannels(query, liveOnly: kind == "Live channels", after: more ? cursor : nil); try Task.checkCancellation(); guard current == query + kind else { return }; channels = more ? channels + page.data : page.data; cursor = page.pagination?.cursor }
        } catch is CancellationError { }
        catch { if current == query + kind { self.error = error.localizedDescription; model.noteConnectionError(error) } }
    }
}

#Preview { SearchView().environment(AppModel()) }
