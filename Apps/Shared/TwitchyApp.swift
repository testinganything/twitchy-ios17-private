import SwiftUI
import TwitchyDesignSystem
import AVKit

@main struct TwitchyApp: App {
    @State private var model: AppModel
    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        #if os(iOS)
        // Must register before launch finishes.
        LiveNotifications.register(model: model)
        if model.personal.data.preferences.liveNotifications {
            LiveNotifications.schedule()
        }
        #endif
    }
    var body: some Scene {
        WindowGroup {
            RootView().environment(model)
                .tint(TwitchyTheme.accentColor(model.personal.data.preferences.accent))
                .preferredColorScheme(model.personal.data.preferences.appearance == .dark ? .dark
                                      : model.personal.data.preferences.appearance == .light ? .light : nil)
                .task { await model.startup() }
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 830)
        .commands { CommandGroup(after: .appInfo) { Button("Twitchy Settings…") { model.showingSettings = true }.keyboardShortcut(",", modifiers: .command) } }
        #endif
    }
}
